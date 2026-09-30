<!-- Your own account: your name, and your password. -->
<script>
  import { api } from '../lib/api.js';
  import PasswordInput from '../lib/PasswordInput.svelte';
  import StrengthMeter from '../lib/StrengthMeter.svelte';
  import { server } from '../lib/server.svelte.js';

  let { user, onRenamed } = $props();

  // svelte-ignore state_referenced_locally
  let name = $state(user.name);
  let nameSaved = $state('');
  let nameError = $state('');

  let current = $state('');
  let password = $state('');
  let again = $state('');
  let passwordSaved = $state('');
  let passwordError = $state('');
  let busy = $state(false);
  let strongEnough = $state(true);

  async function saveName(e) {
    e.preventDefault();
    nameError = '';
    nameSaved = '';
    busy = true;
    try {
      await api('PUT', '/me/name', { name });
      onRenamed(name.trim());
      nameSaved = 'Saved.';
    } catch (err) {
      nameError = err.message;
    }
    busy = false;
  }

  async function savePassword(e) {
    e.preventDefault();
    passwordError = '';
    passwordSaved = '';
    if (password !== again) {
      passwordError = "The two new passwords don't match.";
      return;
    }
    busy = true;
    try {
      const r = await api('PUT', '/me/password', { current, password });
      current = password = again = '';
      passwordSaved = r.signed_out
        ? `Changed. Signed out on ${r.signed_out} other ${r.signed_out === 1 ? 'device' : 'devices'}.`
        : 'Changed.';
    } catch (err) {
      passwordError = err.message;
    }
    busy = false;
  }
</script>

<div class="head">
  <h1>Account</h1>
  <p class="muted">Signed in as {user.username}, {user.role === 'admin' ? 'an admin' : 'a member'}.</p>
</div>

<div class="cards">
  <form class="card" onsubmit={saveName}>
    <h2>Name</h2>
    <p class="muted">How you show up to others here, and at a computer you connect to.</p>
    <div class="field">
      <label for="my-name">Your Name</label>
      <input id="my-name" bind:value={name} autocomplete="name" maxlength="80" required>
    </div>
    {#if nameError}<p class="error" role="alert">{nameError}</p>{/if}
    <div class="end">
      {#if nameSaved}<span class="saved" role="status">{nameSaved}</span>{/if}
      <button class="button primary" disabled={busy || !name.trim() || name.trim() === user.name}>Save Name</button>
    </div>
  </form>

  <form class="card" onsubmit={savePassword}>
    <h2>Password</h2>
    <p class="muted">Changing it signs you out everywhere else.</p>
    <div class="field">
      <label for="current">Current Password</label>
      <PasswordInput id="current" bind:value={current} autocomplete="current-password" required />
    </div>
    <div class="field">
      <label for="new">New Password</label>
      <PasswordInput id="new" bind:value={password} autocomplete="new-password" minlength="10" required />
      <span class="hint">At least 10 characters{server.strongPasswords ? ', and hard to guess' : ''}.</span>
      <StrengthMeter {password} mine={[user.name, user.username]} strong={server.strongPasswords} bind:ok={strongEnough} />
    </div>
    <div class="field">
      <label for="new-again">New Password Again</label>
      <PasswordInput id="new-again" bind:value={again} autocomplete="new-password" required />
    </div>
    {#if passwordError}<p class="error" role="alert">{passwordError}</p>{/if}
    <div class="end">
      {#if passwordSaved}<span class="saved" role="status">{passwordSaved}</span>{/if}
      <button class="button primary" disabled={busy || !strongEnough}>Change Password</button>
    </div>
  </form>
</div>

<style>
  .head { display: flex; flex-direction: column; gap: 6px; margin-bottom: 24px; }
  .cards { display: grid; grid-template-columns: repeat(auto-fit, minmax(320px, 1fr)); gap: 20px; align-items: start; max-width: 960px; }
  .card { display: flex; flex-direction: column; gap: 16px; padding: 24px; border: 1px solid var(--border); border-radius: 14px;
    background: var(--surface); }
  .card h2 { font-size: 17px; }
  .end { display: flex; align-items: center; justify-content: flex-end; gap: 14px; }
  .saved { font-size: 14px; color: var(--online); }
  .hint { font-size: 13px; color: var(--text-3); }
</style>
