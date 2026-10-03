<!-- A new server's first page: the admin account. -->
<script>
  import { api, sendFile, whenBack } from '../lib/api.js';
  import PasswordInput from '../lib/PasswordInput.svelte';
  import StrengthMeter from '../lib/StrengthMeter.svelte';
  import AuthCard from './AuthCard.svelte';

  let { onDone } = $props();
  let code = $state('');
  let name = $state('');
  let username = $state('');
  let password = $state('');
  let again = $state('');
  let error = $state('');
  let busy = $state(false);
  let picker;
  let restoring = $state('');

  // A server being moved or rebuilt starts from a backup instead: the code
  // proves it's the owner, the file is checked, and the server restarts on it.
  async function fromBackup(file) {
    if (!file) return;
    error = '';
    if (!code.trim()) {
      error = 'Enter the setup code first.';
      return;
    }
    busy = true;
    restoring = 'Restoring from the backup.';
    try {
      await sendFile('PUT', '/setup/restore', file, { headers: { 'x-setup-code': code.trim() } });
      restoring = 'Restarting the server. This takes a few seconds.';
      if (await whenBack()) {
        location.assign('/');
        return;
      }
      error = "The server hasn't come back. Start it again, then reload this page.";
    } catch (err) {
      error = err.message;
    }
    restoring = '';
    busy = false;
  }

  async function submit(e) {
    e.preventDefault();
    error = '';
    if (password !== again) {
      error = "The two passwords don't match.";
      return;
    }
    busy = true;
    try {
      await api('POST', '/setup', { code, name, username, password });
      onDone();
    } catch (err) {
      error = err.message;
    } finally {
      busy = false;
    }
  }
</script>

<AuthCard title="Set Up Your Server" lead="You're the first one here, so this account runs the server: people, computers and settings.">
  <form onsubmit={submit} style="display: flex; flex-direction: column; gap: 16px">
    <div class="field">
      <label for="code">Setup Code</label>
      <input id="code" bind:value={code} autocomplete="off" autocapitalize="characters" spellcheck="false" required>
      <span class="hint">It's in the server's log, so only whoever runs the server can set it up: <code>docker logs periscope</code>.</span>
    </div>
    <div class="field">
      <label for="name">Your Name</label>
      <input id="name" bind:value={name} autocomplete="name" required>
    </div>
    <div class="field">
      <label for="username">Username</label>
      <input id="username" bind:value={username} autocomplete="username" autocapitalize="off" required>
    </div>
    <div class="field">
      <label for="password">Password</label>
      <PasswordInput id="password" bind:value={password} autocomplete="new-password" minlength="10" required />
      <StrengthMeter {password} mine={[name, username]} />
      <span class="hint">At least 10 characters.</span>
    </div>
    <div class="field">
      <label for="again">Password Again</label>
      <PasswordInput id="again" bind:value={again} autocomplete="new-password" required />
    </div>
    {#if error}<p class="error" role="alert">{error}</p>{/if}
    {#if restoring}<p class="hint" role="status">{restoring}</p>{/if}
    <button class="button primary" disabled={busy}>Create Account</button>
    <button class="button" type="button" disabled={busy} onclick={() => picker.click()}>Restore From A Backup Instead</button>
    <input bind:this={picker} type="file" accept=".gz,.db,.sqlite,application/gzip" hidden
      onchange={(e) => { const f = e.currentTarget.files[0]; e.currentTarget.value = ''; fromBackup(f); }}>
  </form>
</AuthCard>

<style>
  .hint { font-size: 13px; color: var(--text-3); }
  code { font-family: var(--mono); font-size: 12.5px; }
</style>
