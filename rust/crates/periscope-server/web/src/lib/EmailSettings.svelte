<!-- Settings > Email: the SMTP server the server sends from. Optional:
     without it, password resets and invites are links an admin hands over. -->
<script>
  import { api } from './api.js';
  import Modal from './Modal.svelte';
  import PasswordInput from './PasswordInput.svelte';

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
  let saved = $state('');
  let error = $state('');
  let busy = $state(false);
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
      locked = c.locked;
      loaded = true;
    } catch (e) {
      error = e.message;
    }
  }
  $effect(() => {
    load();
  });

  const body = () => ({ host, port: Number(port) || 587, secure, user: username, pass, from });
  const holding = $derived(pass === KEPT);

  async function save(e) {
    e.preventDefault();
    busy = true;
    error = '';
    saved = '';
    try {
      await api('PUT', '/email', body());
      saved = host ? 'Saved.' : 'Email is off.';
      await load();
    } catch (err) {
      error = err.message;
    }
    busy = false;
  }

  // Test: where to, and the result, with the form as it's typed.
  // Where a test goes: the admin's own address, unless they type another.
  let to = $state('');
  $effect(() => {
    api('GET', '/me/sso').then((m) => { if (!to) to = m.email ?? ''; }).catch(() => {});
  });
  let testError = $state('');
  let tested = $state(false);
  async function test(close) {
    busy = true;
    testError = '';
    try {
      await api('POST', '/email/test', { to, ...body() });
      tested = true;
    } catch (e) {
      testError = e.message;
    }
    busy = false;
  }
</script>

<section class="card" aria-labelledby="email">
  <h2 id="email">Email</h2>
  <p class="muted">
    Optional. With an SMTP server, people can reset a forgotten password themselves, and invites can go to an inbox.
    Without one, both are links you hand over.
  </p>
  {#if locked}
    <p class="lock" role="status">These are set by the server's environment (PERISCOPE_SMTP_...), so they're shown here and can't be changed.</p>
  {/if}
  {#if loaded}
    <form onsubmit={save}>
      <div class="two">
        <div class="field wide">
          <label for="smtp-host">SMTP Server</label>
          <input id="smtp-host" bind:value={host} placeholder="smtp.fastmail.com" autocomplete="off" spellcheck="false" disabled={locked}>
        </div>
        <div class="field">
          <label for="smtp-port">Port</label>
          <input id="smtp-port" type="number" min="1" max="65535" bind:value={port} disabled={locked}>
        </div>
      </div>
      <label class="row">
        <input type="checkbox" class="toggle" bind:checked={secure} disabled={locked}>
        <span><b>TLS from the Start</b><span class="hint">On for port 465. Off for 587, which upgrades by itself where the server offers it.</span></span>
      </label>
      <div class="two">
        <div class="field">
          <label for="smtp-user">Username</label>
          <input id="smtp-user" bind:value={username} autocomplete="off" spellcheck="false" disabled={locked}>
        </div>
        <div class="field">
          <label for="smtp-pass">Password</label>
          {#if holding}
            <div class="held">
              <input id="smtp-pass" value={KEPT} readonly disabled>
              <button class="button small" type="button" disabled={locked} onclick={() => (pass = '')}>Change</button>
            </div>
          {:else}
            <PasswordInput id="smtp-pass" bind:value={pass} autocomplete="new-password" disabled={locked} />
          {/if}
        </div>
      </div>
      <div class="field">
        <label for="smtp-from">From Address</label>
        <input id="smtp-from" bind:value={from} placeholder="Periscope <noreply@example.com>" autocomplete="off" spellcheck="false" disabled={locked}>
      </div>
      {#if error}<p class="error" role="alert">{error}</p>{/if}
      <div class="end">
        {#if saved}<span class="saved" role="status">{saved}</span>{/if}
        <button class="button" type="button" disabled={!host.trim() || !from.trim()} onclick={() => { testing = true; tested = false; testError = ''; }}>Send Test</button>
        {#if !locked}<button class="button primary" disabled={busy}>Save</button>{/if}
      </div>
    </form>
  {/if}
</section>

{#if testing}
  <Modal title="Send a Test Email" onClose={() => (testing = false)}>
    {#snippet children()}
      {#if tested}
        <p class="ok" role="status">Sent to {to}. If it doesn't arrive, look in the spam folder before suspecting the settings.</p>
      {:else}
        <p class="muted">Tries what's in the form now, without saving it.</p>
        <div class="field">
          <label for="test-to">Send It to</label>
          <input id="test-to" type="email" bind:value={to} autocomplete="email" placeholder="you@example.com" required>
        </div>
        {#if testError}<p class="error" role="alert">{testError}</p>{/if}
      {/if}
    {/snippet}
    {#snippet footer(close)}
      {#if tested}
        <button class="button primary" type="button" onclick={close}>Done</button>
      {:else}
        <button class="button" type="button" onclick={close}>Cancel</button>
        <button class="button primary" type="button" disabled={busy || !to.trim()} onclick={() => test(close)}>{busy ? 'Sending…' : 'Send Test'}</button>
      {/if}
    {/snippet}
  </Modal>
{/if}

<style>
  .card { display: flex; flex-direction: column; gap: 16px; padding: 24px; border: 1px solid var(--border); border-radius: 14px;
    background: var(--surface); }
  form { display: flex; flex-direction: column; gap: 16px; }
  .two { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 12px; }
  .two:has(.wide) { grid-template-columns: minmax(0, 1fr) 110px; }
  .field { display: flex; flex-direction: column; gap: 8px; min-width: 0; font-size: 13px; font-weight: 600; }
  .field input { height: 46px; padding: 0 14px; border-radius: var(--radius); border: 1px solid var(--border-strong);
    background: var(--surface); color: var(--text); font-size: 15px; font-weight: 400; }
  .field input:disabled { opacity: 0.6; }
  .held { display: flex; gap: 8px; }
  .held input { flex: 1; min-width: 0; }
  .row { display: flex; gap: 14px; align-items: flex-start; cursor: pointer; font-size: 14px; }
  .row .toggle { margin-top: 2px; }
  .hint { display: block; font-size: 13px; font-weight: 400; color: var(--text-3); }
  .lock { margin: 0; padding: 10px 14px; border-radius: var(--radius); background: var(--raised); color: var(--text-2); font-size: 14px; }
  .end { display: flex; justify-content: flex-end; align-items: center; gap: 10px; flex-wrap: wrap; }
  .saved, .ok { margin: 0; color: var(--online); font-size: 14px; }
  .button.small { height: 46px; padding: 0 16px; font-size: 14px; }
  @media (max-width: 520px) { .two, .two:has(.wide) { grid-template-columns: minmax(0, 1fr); } }
</style>
