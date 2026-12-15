<script>
  import { tick } from 'svelte';
  import { t } from '../lib/i18n.js';
  import { api } from '../lib/api.js';
  import { sixDigits } from '../lib/codes.js';
  import AuthCard from './AuthCard.svelte';
  import PasswordInput from '../lib/PasswordInput.svelte';
  import PlainHttpNote from '../lib/PlainHttpNote.svelte';
  import { helperInvite } from '../lib/helper-invite.js';

  // [next]: the page to go back to once signed in (single sign-on is
  // sent back there by the server; a password sign-in by App).
  let { onDone, next = null } = $props();
  // Opened from an Invite a Helper link while signed out: say why, as the app does.
  const inviting = $derived(next ? helperInvite(location.origin + next) !== null : false);
  let username = $state('');
  let password = $state('');
  let error = $state('');
  let busy = $state(false);
  // Two-step verification on: the password was right, and a code is asked
  // for; from the authenticator app, or a recovery code.
  let asking = $state(false);
  let recovery = $state(false);
  let code = $state('');
  let codeInput = $state();
  // Single sign-on: a button for each provider, and whether passwords still
  // work beside them. ?password=1 shows the form regardless, for an admin
  // whose provider is the thing that's broken.
  let providers = $state([]);
  let passwords = $state(true);
  // Email is set up: "Forgot password?" asks for a link by email.
  let canReset = $state(false);
  // Forgot Password? shows once the server has said whether it can mail a
  // link (without email it says who to ask).
  let loaded = $state(false);
  let forgetting = $state(false);
  // Starts as the username typed for signing in, as the app's.
  let who = $state('');
  let sent = $state('');
  async function forgot(e) {
    e.preventDefault();
    error = '';
    busy = true;
    try {
      sent = (await api('POST', '/forgot', { who })).message;
    } catch (err) {
      error = err.message;
    } finally {
      busy = false;
    }
  }
  const forced = new URLSearchParams(location.search).has('password');

  $effect(() => {
    api('GET', '/auth/providers')
      .then((r) => {
        providers = r.providers;
        passwords = r.password_login;
        canReset = r.can_reset;
        loaded = true;
      })
      .catch(() => {});
    // Back from a provider that said no.
    const q = new URLSearchParams(location.search);
    if (q.has('sso_error')) {
      error = q.get('sso_error');
      history.replaceState(null, '', location.pathname);
    }
  });

  // The sixth digit sends it (spaces, as some apps show the code, are
  // fine), once per code typed.
  let sentFor = '';
  function typed() {
    const digits = sixDigits(code);
    if (!recovery && digits && digits !== sentFor && !busy) {
      sentFor = digits;
      submit();
    }
  }

  async function submit(e) {
    e?.preventDefault();
    error = '';
    busy = true;
    try {
      await api('POST', '/login', { username, password, ...(asking ? { code } : {}) });
      onDone();
    } catch (err) {
      if (err.data?.two_step && !asking) {
        asking = true;
        await tick();
        codeInput?.focus();
      } else {
        error = err.message;
        if (asking) code = '';
        // Not the server turning the code down (no answer, say): the same
        // code can go again.
        if (!err.data?.two_step) sentFor = '';
      }
    } finally {
      busy = false;
    }
  }

  async function other() {
    sentFor = '';
    recovery = !recovery;
    code = '';
    error = '';
    await tick();
    codeInput?.focus();
  }

  function back() {
    sentFor = '';
    asking = false;
    recovery = false;
    code = '';
    error = '';
  }
</script>

<AuthCard title={forgetting ? t('serverForgotTitle') : asking ? t('serverTwoStepTitle') : t('serverSignIn')}>
  {#if forgetting}
    <form onsubmit={forgot} style="display: flex; flex-direction: column; gap: 16px">
      {#if !canReset}
        <!-- No email here: who to ask, and the owner's way back in. -->
        <p class="muted">{t('serverForgotNoEmail')}</p>
        <p class="muted small">{t('serverForgotOwner')}</p>
        <button type="button" class="button" onclick={() => { forgetting = false; }}>{t('loginBackToSignIn')}</button>
      {:else if sent}
        <p class="muted" role="status">{sent}</p>
        <button type="button" class="button" onclick={() => { forgetting = false; sent = ''; who = ''; }}>{t('loginBackToSignIn')}</button>
      {:else}
        <p class="muted">{t('serverForgotBody')}</p>
        <div class="field">
          <label for="who">{t('serverForgotWho')}</label>
          <input id="who" bind:value={who} autocomplete="username" autocapitalize="off" required>
        </div>
        {#if error}<p class="error" role="alert">{error}</p>{/if}
        <button class="button primary" disabled={busy || !who.trim()} aria-busy={busy}>{#if busy}<span class="spinner small" aria-hidden="true"></span>{/if}{t('serverForgotSend')}</button>
        <div class="links"><button type="button" class="link" onclick={() => { forgetting = false; error = ''; }}>{t('commonBack')}</button></div>
      {/if}
    </form>
  {:else}
  <form onsubmit={submit} style="display: flex; flex-direction: column; gap: 16px">
    {#if inviting && !asking}
      <p class="invite-note">{t('helperInviteSignInFirst', { server: location.host })}</p>
    {/if}
    {#if asking}
      <p class="muted">
        {recovery
          ? t('serverTwoStepRecoveryBody')
          : t('serverTwoStepBody')}
      </p>
      <div class="field">
        <label for="code">{recovery ? t('serverRecoveryCode') : t('serverTwoStepCode')}</label>
        {#if recovery}
          <input id="code" bind:this={codeInput} bind:value={code} autocomplete="off" autocapitalize="characters"
            spellcheck="false" maxlength="11" placeholder="XXXXX-XXXXX" required>
        {:else}
          <input id="code" bind:this={codeInput} bind:value={code} autocomplete="one-time-code" inputmode="numeric"
            pattern="[0-9 ]*" maxlength="12" placeholder="123456" required oninput={typed}>
        {/if}
      </div>
      {#if error}<p class="error" role="alert">{error}</p>{/if}
      <button class="button primary" disabled={busy || !code.trim()} aria-busy={busy}>{#if busy}<span class="spinner small" aria-hidden="true"></span>{/if}{t('serverVerify')}</button>
      <button type="button" class="link" onclick={other}>
        {recovery ? t('serverUseAuthenticator') : t('serverUseRecoveryCode')}
      </button>
      <!-- Back, quietly under the rest, not a second link beside the first. -->
      <button type="button" class="link back" onclick={back}>{t('commonBack')}</button>
    {:else}
      {#if providers.length}
        <div class="sso">
          {#each providers as p (p.id)}
            <a class="button provider" href={next ? `/auth/oidc/${p.id}/start?next=${encodeURIComponent(next)}` : `/auth/oidc/${p.id}/start`}>{#if p.logo}<img src="/sso/{p.logo}.svg" alt="" width="20" height="20" />{/if}<span>{t('serverSsoContinue', { provider: p.name })}</span></a>
          {/each}
        </div>
        {#if passwords || forced}<div class="or"><span>{t('serverSsoOr')}</span></div>{/if}
      {/if}
      {#if passwords || forced || !providers.length}
      <div class="field">
        <label for="username">{t('serverUsername')}</label>
        <input id="username" bind:value={username} autocomplete="username" autocapitalize="off" required>
      </div>
      <div class="field">
        <label for="password">{t('serverPasswordLabel')}</label>
        <PasswordInput id="password" bind:value={password} autocomplete="current-password" required />
      </div>
      <PlainHttpNote />
      {#if error}<p class="error" role="alert">{error}</p>{/if}
      <!-- Off until both are filled, and a spinner while it signs in, as the
           app's. -->
      <button class="button primary" disabled={busy || !username.trim() || !password} aria-busy={busy}>{#if busy}<span class="spinner small" aria-hidden="true"></span>{/if}{t('serverSignIn')}</button>
      {#if loaded}<div class="links"><button type="button" class="link" onclick={() => { forgetting = true; error = ''; who = username.trim(); }}>{t('serverForgotPassword')}</button></div>{/if}
      {:else if error}
        <p class="error" role="alert">{error}</p>
      {/if}
    {/if}
  </form>
  {/if}
</AuthCard>

<style>
  .invite-note { margin: 0; font-weight: 600; }
  .links { display: flex; justify-content: space-between; gap: var(--s3); }
  .link { padding: var(--s1) 0; border: 0; background: none; color: var(--accent); font: inherit; font-size: var(--fs-body); cursor: pointer; }
  .link:hover { text-decoration: underline; }
  .back { align-self: center; color: var(--text-2); }
  .muted { margin: 0; }
  .small { font-size: var(--fs-meta); overflow-wrap: anywhere; }
  .sso { display: flex; flex-direction: column; gap: 10px; }
  .provider { display: flex; align-items: center; justify-content: center; gap: 10px; }
  .provider img { flex: none; }
  .or { display: flex; align-items: center; gap: var(--s3); color: var(--text-3); font-size: var(--fs-meta); }
  .or::before, .or::after { content: ''; flex: 1; height: 1px; background: var(--border); }
</style>
