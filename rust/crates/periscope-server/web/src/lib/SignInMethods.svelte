<!-- Account > Sign-In Methods: the email address a provider can find you
     by, and the providers you can sign in with. -->
<script>
  import { api } from './api.js';
  import { t } from './i18n.js';
  import { toast } from './toast.svelte.js';
  import Modal from './Modal.svelte';
  import Spinner from './Spinner.svelte';
  import LoadError from './LoadError.svelte';
  import EditRow from './EditRow.svelte';
  import PasswordInput from './PasswordInput.svelte';
  import { narrow } from './narrow.svelte.js';

  // On a phone, the email opens its form from a row, as the app's.
  let editingEmail = $state(false);

  let info = $state(null);
  let email = $state('');
  let error = $state('');
  let busy = $state(false);

  async function load() {
    try {
      info = await api('GET', '/me/sso');
      email = info.email ?? '';
    } catch (e) {
      error = e.message;
    }
  }
  $effect(() => {
    load();
    // Back from adding one at the provider.
    const q = new URLSearchParams(location.search);
    if (q.has('sso_error')) error = q.get('sso_error');
    if (q.has('linked')) toast(t('accountSignInAddedPlain'));
    // The provider's account comes back held for a yes: asked here, by
    // name, so a start link someone else sent can't add theirs unseen.
    if (q.has('sso_confirm')) ask(q.get('sso_confirm'));
    if (q.has('sso_error') || q.has('linked') || q.has('sso_confirm')) history.replaceState(null, '', location.pathname);
  });

  let confirming = $state(null);
  async function ask(code) {
    try {
      confirming = { code, ...(await api('GET', `/me/sso/confirm/${encodeURIComponent(code)}`)) };
    } catch (e) {
      error = e.message;
    }
  }
  async function answer(yes, close) {
    const code = confirming?.code;
    confirming = null;
    close?.();
    if (!code) return;
    error = '';
    try {
      if (yes) {
        await api('POST', `/me/sso/confirm/${encodeURIComponent(code)}`, {});
        toast(t('accountSignInAddedPlain'));
        await load();
      } else {
        await api('DELETE', `/me/sso/confirm/${encodeURIComponent(code)}`);
      }
    } catch (e) {
      error = e.message;
    }
  }

  // Changing the address takes the account's password (the server needs
  // it: a sign-in left open somewhere can't move the address a reset link
  // goes to), asked for once Save is pressed, as the app's Account does. An
  // account with no password needs a fresh sign-in instead, which the
  // server checks and says.
  let askingPassword = $state(false);
  let emailPassword = $state('');
  let passwordError = $state('');
  function endAsking() {
    askingPassword = false;
    emailPassword = '';
    passwordError = '';
  }

  async function saveEmail(e) {
    e.preventDefault();
    if (info.has_password !== false && !askingPassword) {
      error = '';
      emailPassword = '';
      passwordError = '';
      editingEmail = false;
      askingPassword = true;
      return;
    }
    busy = true;
    error = '';
    passwordError = '';
    try {
      await api('PUT', '/me/email', askingPassword ? { email, password: emailPassword } : { email });
      toast(t('manageSaved'));
      editingEmail = false;
      endAsking();
      await load();
    } catch (err) {
      if (askingPassword) passwordError = err.message;
      else error = err.message;
    }
    busy = false;
  }

  // Removing one asks first, as the app's Account does.
  let removing = $state(null);
  async function unlink(p, close) {
    close?.();
    error = '';
    try {
      await api('DELETE', `/me/sso/${p.id}`);
      toast(t('accountSignInRemoved'));
      await load();
    } catch (e) {
      error = e.message;
    }
  }

  const unlinked = $derived((info?.available ?? []).filter((a) => !info.links.some((l) => l.id === a.id)));
</script>

{#if info}
  <section class="card panel" aria-labelledby="signin">
    <h2 id="signin">{info.available.length || info.links.length ? t('accountEmailAndSignIn') : t('accountEmail')}</h2>
    {#if narrow.on}
      <p class="muted">{t('accountEmailBody')}</p>
      <div class="rows">
        <EditRow icon="at" label={t('accountEmail')} value={info.email || t('manageNotSet')}
          onclick={() => { email = info.email ?? ''; error = ''; editingEmail = true; }} />
      </div>
    {:else}
      <form class="mail" onsubmit={saveEmail}>
        <div class="field">
          <label for="my-email">{t('accountEmailLabel')}</label>
          <div class="with-save">
            <input id="my-email" type="email" bind:value={email} autocomplete="email" maxlength="120">
            <button class="button primary" disabled={busy || email.trim() === (info.email ?? '')}>{t('manageSave')}</button>
          </div>
          <span class="hint">{t('accountEmailBody')}</span>
        </div>
      </form>
    {/if}

    {#if info.links.length}
      <ul class="list">
        {#each info.links as l (l.id)}
          <li><span>{#if l.logo}<img class="logo" src="/sso/{l.logo}.svg" alt="" width="18" height="18" />{/if}<b>{l.name}</b>{#if l.email}<span class="sub"> {l.email}</span>{/if}</span>
            <button class="button small" type="button" onclick={() => (removing = l)}>{t('manageRemove')}</button></li>
        {/each}
      </ul>
    {/if}
    {#if unlinked.length}
      <div class="add">
        {#each unlinked as a (a.id)}
          <a class="button" href="/auth/oidc/{a.id}/start?link=1">{#if a.logo}<img class="logo" src="/sso/{a.logo}.svg" alt="" width="18" height="18" />{/if}{t('accountSignInAdd', { provider: a.name })}</a>
        {/each}
      </div>
    {/if}
    {#if error}<p class="error" role="alert">{error}</p>{/if}
  </section>
{:else if error}
  <section class="card panel">
    <LoadError {error} onRetry={load} />
  </section>
{:else}
  <section class="card panel"><Spinner /></section>
{/if}


{#if editingEmail}
  <Modal title={t('accountEmailTitle')} onClose={() => (editingEmail = false)}>
    {#snippet children()}
      <form id="email-edit" class="field" onsubmit={saveEmail}>
        <label for="my-email-edit">{t('accountEmailLabel')}</label>
        <input id="my-email-edit" type="email" bind:value={email} autocomplete="email" maxlength="120">
        <span class="hint">{t('accountEmailBody')}</span>
      </form>
      {#if error}<p class="error" role="alert">{error}</p>{/if}
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button primary" form="email-edit" disabled={busy || email.trim() === (info.email ?? '')}>{t('manageSave')}</button>
    {/snippet}
  </Modal>
{/if}

{#if askingPassword}
  <Modal title={t('accountEmailTitle')} onClose={endAsking}>
    {#snippet children()}
      <p class="muted">{t('accountEmailPasswordAsk')}</p>
      <form id="email-password" class="field" onsubmit={saveEmail}>
        <label for="email-password-field">{t('accountPassword')}</label>
        <PasswordInput id="email-password-field" bind:value={emailPassword} autocomplete="current-password" required />
      </form>
      {#if passwordError}<p class="error" role="alert">{passwordError}</p>{/if}
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button primary" form="email-password" disabled={busy || !emailPassword}>{t('manageSave')}</button>
    {/snippet}
  </Modal>
{/if}

{#if confirming}
  <Modal title={t('accountSsoConfirmTitle', { provider: confirming.provider })} onClose={() => answer(false)}>
    {#snippet children()}<p>{t('accountSsoConfirmBody', { provider: confirming.provider, account: confirming.account, name: confirming.name, username: confirming.username })}</p>{/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={() => answer(false, close)}>{t('commonCancel')}</button>
      <button class="button primary" type="button" onclick={() => answer(true, close)}>{t('accountSsoConfirmAdd')}</button>
    {/snippet}
  </Modal>
{/if}

{#if removing}
  <Modal title={t('accountSignInRemoveTitle', { provider: removing.name })} onClose={() => (removing = null)}>
    {#snippet children()}<p>{t('accountSignInRemoveBody')}</p>{/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button danger" type="button" onclick={() => unlink(removing, close)}>{t('manageRemove')}</button>
    {/snippet}
  </Modal>
{/if}
<style>
  .with-save { display: flex; gap: var(--s3); }
  .with-save input { flex: 1; min-width: 0; }
  .rows { margin: 0 calc(-1 * var(--s5)); border-top: 1px solid var(--border); }
  .rows:not(:last-child) { border-bottom: 1px solid var(--border); }
  /* Last in its card: to its foot, as the app's group rows. */
  .rows:last-child { margin-bottom: calc(-1 * var(--s5)); border-radius: 0 0 var(--r-md) var(--r-md); overflow: hidden; }
  :global(:root[data-compact]) .rows { margin-inline: -18px; }
  :global(:root[data-compact]) .rows:last-child { margin-bottom: calc(-1 * var(--s4)); }
  .list { margin: 0; padding: 0; list-style: none; border: 1px solid var(--border); border-radius: var(--r-md); }
  .list li { display: flex; align-items: center; justify-content: space-between; gap: var(--s3); padding: 10px 14px; border-bottom: 1px solid var(--border); }
  .list li:last-child { border-bottom: 0; }
  .sub { color: var(--text-2); font-size: var(--fs-meta); margin-inline-start: var(--s2); }
  .add { display: flex; gap: var(--s2); flex-wrap: wrap; }
</style>
