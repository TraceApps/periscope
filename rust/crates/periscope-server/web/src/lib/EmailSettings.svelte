<!-- Server > Email: the SMTP server the server sends from. Optional:
     without it, password resets and invites are links an admin hands over. -->
<script>
  import { t } from './i18n.js';
  import { api } from './api.js';
  import Modal from './Modal.svelte';
  import PasswordInput from './PasswordInput.svelte';
  import Spinner from './Spinner.svelte';
  import LoadError from './LoadError.svelte';
  import { toast } from './toast.svelte.js';

  // bare: in a phone's sheet (its title is the sheet's), without the
  // card; onSaved: after a save, as to close it.
  let { bare = false, onSaved = null } = $props();

  // What the server sends in place of a saved password.
  const KEPT = '••••••••';

  let loaded = $state(false);
  let locked = $state(false);
  let host = $state('');
  let port = $state(587);
  let secure = $state(false);
  let username = $state('');
  let pass = $state('');
  let from = $state('');
  let error = $state('');
  let loadError = $state('');
  let busy = $state(false);
  let saving = $state(false);
  let testing = $state(false);

  async function load() {
    try {
      const c = await api('GET', '/email');
      host = c.host;
      port = c.port;
      secure = c.secure;
      username = c.user;
      pass = c.pass;
      from = c.from;
      saved = { host: c.host, port: c.port, secure: c.secure, user: c.user, kept: c.pass === KEPT };
      locked = c.locked;
      loaded = true;
      loadError = '';
    } catch (e) {
      if (loaded) error = e.message;
      else loadError = e.message;
    }
  }
  $effect(() => {
    load();
  });

  const body = () => ({ host, port: Number(port) || 587, secure, user: username, pass, from });
  const holding = $derived(pass === KEPT);
  // A saved password only goes to the server it was saved for, as it was
  // saved (the server holds to it): another server, port, username, or TLS
  // changed, asks for it again.
  let saved = $state({ host: '', port: 587, secure: false, user: '', kept: false });
  const elsewhere = $derived(saved.kept && (host.trim().toLowerCase() !== saved.host.trim().toLowerCase()
    || (Number(port) || 587) !== (Number(saved.port) || 587) || secure !== saved.secure || username.trim() !== saved.user.trim()));
  // Asked for by that alone, it's kept again when the server and username
  // go back to the saved ones with nothing typed.
  let askedAgain = false;
  $effect(() => {
    if (elsewhere && pass === KEPT) {
      pass = '';
      askedAgain = true;
    } else if (!elsewhere && askedAgain && pass === '') {
      pass = KEPT;
      askedAgain = false;
    }
  });

  async function save(e) {
    e.preventDefault();
    busy = true;
    saving = true;
    error = '';
    try {
      await api('PUT', '/email', body());
      toast(host ? t('adminEmailSaved') : t('adminEmailTurnedOff'));
      await load();
      onSaved?.();
    } catch (err) {
      error = err.message;
    }
    busy = false;
    saving = false;
  }

  // Test: where to, and the result, with the form as it's typed.
  // Where a test goes: the admin's own address, unless they type another.
  let to = $state('');
  $effect(() => {
    api('GET', '/me/sso').then((m) => { if (!to) to = m.email ?? ''; }).catch(() => {});
  });
  let testError = $state('');
  async function test(close) {
    busy = true;
    testError = '';
    try {
      await api('POST', '/email/test', { to, ...body() });
      close();
      toast(t('adminEmailTestSent'), { ms: 7000 });
    } catch (e) {
      testError = e.message;
    }
    busy = false;
  }
</script>

<section class={bare ? 'bare' : 'card panel'} aria-labelledby={bare ? null : 'email'}>
  {#if !bare}<h2 id="email">{t('adminEmail')}</h2>{/if}
  <p class="muted">{t('adminEmailBody')}</p>
  {#if locked}
    <p class="lock" role="status">{t('adminEmailLocked')}</p>
  {/if}
  {#if loaded}
    <form onsubmit={save}>
      <div class="two">
        <div class="field wide">
          <label for="smtp-host">{t('adminEmailHost')}</label>
          <input id="smtp-host" bind:value={host} placeholder="smtp.fastmail.com" autocomplete="off" spellcheck="false" disabled={locked}>
        </div>
        <div class="field">
          <label for="smtp-port">{t('adminEmailPort')}</label>
          <input id="smtp-port" type="number" min="1" max="65535" bind:value={port} disabled={locked}>
        </div>
      </div>
      <label class="row">
        <input type="checkbox" role="switch" class="toggle" bind:checked={secure} disabled={locked}>
        <span><b>{t('adminEmailSecure')}</b><span class="hint">{t('adminEmailSecureBody')}</span></span>
      </label>
      <div class="two">
        <div class="field">
          <label for="smtp-user">{t('adminEmailUser')}</label>
          <input id="smtp-user" bind:value={username} autocomplete="off" spellcheck="false" disabled={locked}>
        </div>
        <div class="field">
          <label for="smtp-pass">{t('adminEmailPass')}</label>
          {#if holding}
            <div class="held">
              <input id="smtp-pass" value={KEPT} readonly disabled>
              <button class="button small" type="button" disabled={locked} onclick={() => { pass = ''; askedAgain = false; }}>{t('adminEmailPassChange')}</button>
            </div>
          {:else}
            <PasswordInput id="smtp-pass" bind:value={pass} autocomplete="new-password" disabled={locked} />
            {#if elsewhere}<span class="hint">{t('adminEmailPassAgain')}</span>{/if}
          {/if}
        </div>
      </div>
      <div class="field">
        <label for="smtp-from">{t('adminEmailFrom')}</label>
        <input id="smtp-from" bind:value={from} placeholder={t('adminEmailFromHint')} autocomplete="off" spellcheck="false" disabled={locked}>
      </div>
      {#if error}<p class="error" role="alert">{error}</p>{/if}
      <div class="end">
        <button class="button" type="button" disabled={!host.trim() || !from.trim()} onclick={() => { testing = true; testError = ''; }}>{t('adminEmailTest')}</button>
        {#if !locked}<button class="button primary" disabled={busy}>{saving ? t('adminEmailSaving') : t('manageSave')}</button>{/if}
      </div>
    </form>
  {:else if loadError}
    <LoadError error={loadError} onRetry={load} />
  {:else}
    <Spinner />
  {/if}
</section>

{#if testing}
  <Modal title={t('adminEmailTestTitle')} onClose={() => (testing = false)}>
    {#snippet children()}
      <p class="muted">{t('adminEmailTestBody')}</p>
      <div class="field">
        <label for="test-to">{t('adminEmailTestTo')}</label>
        <input id="test-to" type="email" bind:value={to} autocomplete="email" placeholder="you@example.com" required>
      </div>
      {#if testError}<p class="error" role="alert">{testError}</p>{/if}
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button primary" type="button" disabled={busy || !to.trim()} onclick={() => test(close)}>{busy ? t('adminEmailSending') : t('adminEmailTest')}</button>
    {/snippet}
  </Modal>
{/if}

<style>
  .bare { display: flex; flex-direction: column; gap: var(--s4); }
  form { display: flex; flex-direction: column; gap: var(--s4); }
  .two { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: var(--s3); }
  .two:has(.wide) { grid-template-columns: minmax(0, 1fr) 110px; }
  .field { display: flex; flex-direction: column; gap: var(--s2); min-width: 0; font-size: var(--fs-meta); font-weight: 600; }
  .held { display: flex; gap: var(--s2); }
  .held input { flex: 1; min-width: 0; }
  /* The switch on the right, as everywhere (the app's too). */
  .row { display: flex; flex-direction: row-reverse; justify-content: space-between; gap: 14px; align-items: flex-start; cursor: pointer; font-size: var(--fs-body); }
  .row .toggle { margin-top: 2px; flex: none; }
  .hint { display: block; font-size: var(--fs-meta); font-weight: 400; color: var(--text-3); }
  .lock { margin: 0; padding: 10px 14px; border-radius: var(--r-md); background: var(--raised); color: var(--text-2); font-size: var(--fs-body); }
  .end { display: flex; justify-content: flex-end; align-items: center; gap: 10px; flex-wrap: wrap; }
  .button.small { height: 44px; padding: 0 var(--s4); font-size: var(--fs-body); }
  @media (max-width: 520px) { .two, .two:has(.wide) { grid-template-columns: minmax(0, 1fr); } }
</style>
