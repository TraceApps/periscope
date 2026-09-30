<script>
  import { tick } from 'svelte';
  import { api } from '../lib/api.js';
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

  async function submit(e) {
    e.preventDefault();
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
      }
    } finally {
      busy = false;
    }
  }

  async function other() {
    recovery = !recovery;
    code = '';
    error = '';
    await tick();
    codeInput?.focus();
  }

  function back() {
    asking = false;
    recovery = false;
    code = '';
    error = '';
  }
</script>

<AuthCard title={asking ? 'Two-Step Verification' : 'Sign In'}>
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
            pattern="[0-9 ]*" maxlength="7" placeholder="123456" required>
        {/if}
      </div>
      {#if error}<p class="error" role="alert">{error}</p>{/if}
      <button class="button primary" disabled={busy}>Verify</button>
      <div class="links">
        <button type="button" class="link" onclick={other}>
          {recovery ? 'Use the Authenticator App' : 'Use a Recovery Code'}
        </button>
        <button type="button" class="link" onclick={back}>Back</button>
      </div>
    {:else}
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
    {/if}
  </form>
</AuthCard>

<style>
  .links { display: flex; justify-content: space-between; gap: 12px; }
  .link { padding: 4px 0; border: 0; background: none; color: var(--accent); font: inherit; font-size: 14px; cursor: pointer; }
  .link:hover { text-decoration: underline; }
  .muted { margin: 0; }
</style>
