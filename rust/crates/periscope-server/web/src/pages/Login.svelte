<script>
  import { api } from '../lib/api.js';
  import AuthCard from './AuthCard.svelte';
  import PasswordInput from '../lib/PasswordInput.svelte';

  let { onDone } = $props();
  let username = $state('');
  let password = $state('');
  let error = $state('');
  let busy = $state(false);

  async function submit(e) {
    e.preventDefault();
    error = '';
    busy = true;
    try {
      await api('POST', '/login', { username, password });
      onDone();
    } catch (err) {
      error = err.message;
    } finally {
      busy = false;
    }
  }
</script>

<AuthCard title="Sign In">
  <form onsubmit={submit} style="display: flex; flex-direction: column; gap: 16px">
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
  </form>
</AuthCard>
