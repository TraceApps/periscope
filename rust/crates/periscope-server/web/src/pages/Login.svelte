<script>
  import { tick } from 'svelte';
  import { api } from '../lib/api.js';
  import { sixDigits } from '../lib/codes.js';
  import AuthCard from './AuthCard.svelte';
  import PasswordInput from '../lib/PasswordInput.svelte';

  let { onDone } = $props();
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
  let forgetting = $state(false);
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

<AuthCard title={forgetting ? 'Reset Your Password' : asking ? 'Two-Step Verification' : 'Sign In'}>
  {#if forgetting}
    <form onsubmit={forgot} style="display: flex; flex-direction: column; gap: 16px">
      {#if sent}
        <p class="muted" role="status">{sent}</p>
        <button type="button" class="button" onclick={() => { forgetting = false; sent = ''; who = ''; }}>Back to Sign In</button>
      {:else}
        <p class="muted">Enter your username or email address, and a link to choose a new password is sent to the address on your account.</p>
        <div class="field">
          <label for="who">Username or Email</label>
          <input id="who" bind:value={who} autocomplete="username" autocapitalize="off" required>
        </div>
        {#if error}<p class="error" role="alert">{error}</p>{/if}
        <button class="button primary" disabled={busy || !who.trim()}>Send Link</button>
        <div class="links"><button type="button" class="link" onclick={() => { forgetting = false; error = ''; }}>Back</button></div>
      {/if}
    </form>
  {:else}
  <form onsubmit={submit} style="display: flex; flex-direction: column; gap: 16px">
    {#if asking}
      <p class="muted">
        {recovery
          ? 'Enter one of the recovery codes you kept when you turned this on. Each works once.'
          : 'Enter the 6-digit code from your authenticator app.'}
      </p>
      <div class="field">
        <label for="code">{recovery ? 'Recovery Code' : 'Code'}</label>
        {#if recovery}
          <input id="code" bind:this={codeInput} bind:value={code} autocomplete="off" autocapitalize="characters"
            spellcheck="false" maxlength="11" placeholder="XXXXX-XXXXX" required>
        {:else}
          <input id="code" bind:this={codeInput} bind:value={code} autocomplete="one-time-code" inputmode="numeric"
            pattern="[0-9 ]*" maxlength="12" placeholder="123456" required oninput={typed}>
        {/if}
      </div>
      {#if error}<p class="error" role="alert">{error}</p>{/if}
      <button class="button primary" disabled={busy}>Verify</button>
      <button type="button" class="link" onclick={other}>
        {recovery ? 'Use the Authenticator App' : 'Use a Recovery Code'}
      </button>
      <!-- Back, quietly under the rest, not a second link beside the first. -->
      <button type="button" class="link back" onclick={back}>Back</button>
    {:else}
      {#if providers.length}
        <div class="sso">
          {#each providers as p (p.id)}
            <a class="button provider" href="/auth/oidc/{p.id}/start">{#if p.logo}<img src="/sso/{p.logo}.svg" alt="" width="20" height="20" />{/if}<span>Continue with {p.name}</span></a>
          {/each}
        </div>
        {#if passwords || forced}<div class="or"><span>or</span></div>{/if}
      {/if}
      {#if passwords || forced || !providers.length}
      <div class="field">
        <label for="username">Username</label>
        <input id="username" bind:value={username} autocomplete="username" autocapitalize="off" required>
      </div>
      <div class="field">
        <label for="password">Password</label>
        <PasswordInput id="password" bind:value={password} autocomplete="current-password" required />
      </div>
      {#if error}<p class="error" role="alert">{error}</p>{/if}
      <button class="button primary" disabled={busy}>Sign In</button>
      {#if canReset}<div class="links"><button type="button" class="link" onclick={() => { forgetting = true; error = ''; }}>Forgot Password?</button></div>{/if}
      {:else if error}
        <p class="error" role="alert">{error}</p>
      {/if}
    {/if}
  </form>
  {/if}
</AuthCard>

<style>
  .links { display: flex; justify-content: space-between; gap: 12px; }
  .link { padding: 4px 0; border: 0; background: none; color: var(--accent); font: inherit; font-size: 14px; cursor: pointer; }
  .link:hover { text-decoration: underline; }
  .back { align-self: center; color: var(--text-2); }
  .muted { margin: 0; }
  .sso { display: flex; flex-direction: column; gap: 10px; }
  .provider { display: flex; align-items: center; justify-content: center; gap: 10px; }
  .provider img { flex: none; }
  .or { display: flex; align-items: center; gap: 12px; color: var(--text-3); font-size: 13px; }
  .or::before, .or::after { content: ''; flex: 1; height: 1px; background: var(--border); }
</style>
