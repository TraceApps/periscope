<!-- An invite link (someone new makes their account) or a reset link (a
     new password), opened by whoever it was sent to: no sign-in. -->
<script>
  import { api } from '../lib/api.js';
  import { until } from '../lib/time.js';
  import PasswordInput from '../lib/PasswordInput.svelte';
  import StrengthMeter from '../lib/StrengthMeter.svelte';
  import { server } from '../lib/server.svelte.js';
  import AuthCard from './AuthCard.svelte';

  let { token } = $props();
  let info = $state(null);
  let problem = $state('');
  let name = $state('');
  let username = $state('');
  let password = $state('');
  let again = $state('');
  let error = $state('');
  let busy = $state(false);
  // Strong enough for this server's policy (StrengthMeter).
  let strongEnough = $state(true);

  $effect(() => {
    api('GET', `/invite/${encodeURIComponent(token)}`)
      .then((i) => (info = i))
      .catch((e) => (problem = e.status === 404 ? "This link isn't one this server made. Check it was copied whole." : e.message));
  });

  const reset = $derived(info?.kind === 'reset');

  async function submit(e) {
    e.preventDefault();
    error = '';
    if (password !== again) {
      error = "The two passwords don't match.";
      return;
    }
    busy = true;
    try {
      await api('POST', `/invite/${encodeURIComponent(token)}`, reset ? { password } : { name, username, password });
      // Signed in: on to the server's own pages.
      location.replace('/');
    } catch (err) {
      error = err.message;
      busy = false;
    }
  }
</script>

{#if problem}
  <AuthCard title="This Link Doesn't Work" lead={problem} />
{:else if !info}
  <p class="muted" style="padding: 40px; text-align: center">Loading…</p>
{:else if info.used}
  <AuthCard title="Already Used" lead="Each link works once. Ask {info.by} for a new one if you still need it.">
    <a class="button" href="/">Go to Sign In</a>
  </AuthCard>
{:else if !info.usable}
  <AuthCard title="This Link Has Run Out" lead="Ask {info.by} for a new one." />
{:else}
  <AuthCard
    title={reset ? 'Choose a New Password' : 'Join Periscope'}
    lead={reset
      ? `For ${info.person}. You're signed out everywhere else once it's set.`
      : `${info.by} invited you${info.role === 'admin' ? ' as an admin' : ''}. Choose how you'll sign in.`}>
    <form onsubmit={submit} style="display: flex; flex-direction: column; gap: 16px">
      {#if !reset}
        <div class="field">
          <label for="name">Your Name</label>
          <input id="name" bind:value={name} autocomplete="name" maxlength="80" required>
        </div>
        <div class="field">
          <label for="username">Username</label>
          <input id="username" bind:value={username} autocomplete="username" autocapitalize="off" maxlength="40" required>
        </div>
      {/if}
      <div class="field">
        <label for="password">{reset ? 'New Password' : 'Password'}</label>
        <PasswordInput id="password" bind:value={password} autocomplete="new-password" minlength="10" required />
        <span class="hint">At least 10 characters{server.strongPasswords ? ', and hard to guess' : ''}.</span>
        <StrengthMeter {password} mine={[name, username, info.person]} strong={server.strongPasswords} bind:ok={strongEnough} />
      </div>
      <div class="field">
        <label for="again">Password Again</label>
        <PasswordInput id="again" bind:value={again} autocomplete="new-password" required />
      </div>
      {#if error}<p class="error" role="alert">{error}</p>{/if}
      <button class="button primary" disabled={busy || !strongEnough}>{reset ? 'Set Password' : 'Create Account'}</button>
      <p class="hint">This link works once, {until(info.expires)}.</p>
    </form>
  </AuthCard>
{/if}

<style>
  .hint { font-size: 13px; color: var(--text-3); }
</style>
