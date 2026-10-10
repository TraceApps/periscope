<!-- Your own account: how the page looks, your name, your password, and the
     routers your machines wake through. -->
<script>
  import { api } from '../lib/api.js';
  import Icon from '../lib/Icon.svelte';
  import PasswordInput from '../lib/PasswordInput.svelte';
  import StrengthMeter from '../lib/StrengthMeter.svelte';
  import { server } from '../lib/server.svelte.js';
  import Modal from '../lib/Modal.svelte';
  import Copy from '../lib/Copy.svelte';
  import AppearanceCard from '../lib/AppearanceCard.svelte';
  import SignInMethods from '../lib/SignInMethods.svelte';
  import SyncCard from '../lib/SyncCard.svelte';
  import WakeRoutersCard from '../lib/WakeRoutersCard.svelte';
  import { toast } from '../lib/toast.svelte.js';

  let { user, onRenamed } = $props();

  // svelte-ignore state_referenced_locally
  let name = $state(user.name);
  let nameError = $state('');

  let current = $state('');
  let password = $state('');
  let again = $state('');
  let passwordError = $state('');
  let busy = $state(false);
  let strongEnough = $state(true);

  // Two-step verification: on or off, and the recovery codes left.
  // svelte-ignore state_referenced_locally
  let twoStep = $state(!!user.two_step);
  // svelte-ignore state_referenced_locally
  let codesLeft = $state(user.recovery_codes_left ?? 0);
  // Setting up: the secret to scan, then the recovery codes to keep.
  let setup = $state(null);
  let setupCode = $state('');
  let codes = $state(null);
  // Turning off, or new recovery codes: the password first.
  let confirming = $state(null);
  let confirmPassword = $state('');
  let twoStepError = $state('');

  // A phone has the authenticator app: its link opens it.
  const touch = typeof matchMedia === 'function' && matchMedia('(pointer: coarse)').matches;

  async function refresh() {
    const me = await api('GET', '/me');
    twoStep = !!me.two_step;
    codesLeft = me.recovery_codes_left ?? 0;
  }

  async function startSetup() {
    twoStepError = '';
    setupCode = '';
    codes = null;
    try {
      setup = await api('POST', '/me/two-step');
    } catch (err) {
      twoStepError = err.message;
    }
  }

  async function turnOn(e) {
    e.preventDefault();
    twoStepError = '';
    busy = true;
    try {
      codes = (await api('POST', '/me/two-step/confirm', { code: setupCode })).recovery_codes;
      setup = null;
      await refresh();
    } catch (err) {
      twoStepError = err.message;
    }
    busy = false;
  }

  async function withPassword(e) {
    e.preventDefault();
    twoStepError = '';
    busy = true;
    try {
      if (confirming === 'off') {
        await api('POST', '/me/two-step/off', { password: confirmPassword });
      } else {
        codes = (await api('POST', '/me/two-step/recovery-codes', { password: confirmPassword })).recovery_codes;
      }
      if (confirming === 'off') toast('Two-step verification is off.');
      confirming = null;
      confirmPassword = '';
      await refresh();
    } catch (err) {
      twoStepError = err.message;
    }
    busy = false;
  }

  function downloadCodes() {
    const text = `Recovery codes for ${user.username}${server.name ? ` on ${server.name}` : ''}\n`
      + 'Each signs you in once, in place of a code from your authenticator app.\n\n'
      + codes.join('\n') + '\n';
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([text], { type: 'text/plain' }));
    a.download = 'periscope-recovery-codes.txt';
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  }

  async function saveName(e) {
    e.preventDefault();
    nameError = '';
    busy = true;
    try {
      await api('PUT', '/me/name', { name });
      onRenamed(name.trim());
      toast('Saved.');
    } catch (err) {
      nameError = err.message;
    }
    busy = false;
  }

  async function savePassword(e) {
    e.preventDefault();
    passwordError = '';
    if (password !== again) {
      passwordError = "The passwords don't match.";
      return;
    }
    busy = true;
    try {
      const r = await api('PUT', '/me/password', { current, password });
      current = password = again = '';
      toast(r.signed_out
        ? `Password changed. ${r.signed_out === 1 ? '1 other device was' : `${r.signed_out} other devices were`} signed out.`
        : 'Password changed.');
    } catch (err) {
      passwordError = err.message;
    }
    busy = false;
  }
</script>

<div class="head">
  <h1>Account</h1>
  <p class="muted">Signed in as {user.username} ({user.role === 'admin' ? 'admin' : 'member'}).</p>
</div>

<div class="cards">
  <AppearanceCard />

  <form class="card" onsubmit={saveName}>
    <h2>Name</h2>
    <p class="muted">How you show up to others here, and at a computer you connect to.</p>
    <div class="field">
      <label for="my-name">Your Name</label>
      <input id="my-name" bind:value={name} autocomplete="name" maxlength="80" required>
    </div>
    {#if nameError}<p class="error" role="alert">{nameError}</p>{/if}
    <div class="end">
      <button class="button primary" disabled={busy || !name.trim() || name.trim() === user.name}>Save Name</button>
    </div>
  </form>

  <SignInMethods />
  <SyncCard />
  <WakeRoutersCard {user} />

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
      <button class="button primary" disabled={busy || !strongEnough}>Change Password</button>
    </div>
  </form>

  <section class="card">
    <h2>Two-Step Verification</h2>
    {#if twoStep}
      <p class="muted">
        <span class="on">On.</span> Signing in asks for a code from your authenticator app as well as your password.
        {codesLeft === 1 ? '1 recovery code is' : `${codesLeft} recovery codes are`} left.
      </p>
    {:else}
      <p class="muted">Ask for a code from an authenticator app when you sign in, so your password alone isn't enough.</p>
    {/if}
    {#if twoStepError && !setup && !confirming}<p class="error" role="alert">{twoStepError}</p>{/if}
    <div class="end">
      {#if twoStep}
        <button class="button" type="button" onclick={() => { confirming = 'codes'; twoStepError = ''; }}>New Recovery Codes</button>
        <button class="button" type="button" onclick={() => { confirming = 'off'; twoStepError = ''; }}>Turn Off</button>
      {:else}
        <button class="button primary" type="button" onclick={startSetup}>Set Up</button>
      {/if}
    </div>
  </section>
</div>

{#if setup}
  <Modal title="Set Up Two-Step Verification" onClose={() => { setup = null; twoStepError = ''; }}>
    {#snippet children()}
      <p class="muted">Scan this with your authenticator app, then enter the code it shows.</p>
      <div class="qr">{@html setup.qr}</div>
      {#if touch}<a class="button" href={setup.uri}>Open in Authenticator App</a>{/if}
      <Copy label="Or Enter This Key" value={setup.secret} />
      <form id="turn-on" onsubmit={turnOn} class="field">
        <label for="setup-code">Code</label>
        <input id="setup-code" bind:value={setupCode} autocomplete="one-time-code" inputmode="numeric"
          pattern="[0-9 ]*" maxlength="7" placeholder="123456" required>
      </form>
      {#if twoStepError}<p class="error" role="alert">{twoStepError}</p>{/if}
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>Cancel</button>
      <button class="button primary" form="turn-on" disabled={busy}>Turn On</button>
    {/snippet}
  </Modal>
{/if}

{#if codes}
  <Modal title="Recovery Codes" onClose={() => (codes = null)}>
    {#snippet children()}
      <p class="muted">
        Keep these somewhere safe, apart from your phone. Each signs you in once if you can't use your authenticator
        app. They're shown only now.
      </p>
      <ol class="codes">{#each codes as c (c)}<li>{c}</li>{/each}</ol>
      <div class="end">
        <button class="button" type="button" onclick={() => navigator.clipboard?.writeText(codes.join('\n')).then(() => toast('Copied.'), () => toast("Couldn't copy them. Download them instead.", { error: true }))}><Icon name="copy" size={18} />Copy All</button>
        <button class="button" type="button" onclick={downloadCodes}><Icon name="download" size={18} />Download</button>
      </div>
    {/snippet}
    {#snippet footer(close)}
      <button class="button primary" type="button" onclick={close}>Done</button>
    {/snippet}
  </Modal>
{/if}

{#if confirming}
  <Modal title={confirming === 'off' ? 'Turn Off Two-Step Verification?' : 'New Recovery Codes'}
    onClose={() => { confirming = null; confirmPassword = ''; twoStepError = ''; }}>
    {#snippet children()}
      <p class="muted">
        {confirming === 'off'
          ? 'Signing in will take only your password. Your recovery codes stop working.'
          : 'Your old recovery codes stop working.'}
      </p>
      <form id="with-password" onsubmit={withPassword} class="field">
        <label for="confirm-password">Your Password</label>
        <PasswordInput id="confirm-password" bind:value={confirmPassword} autocomplete="current-password" required />
      </form>
      {#if twoStepError}<p class="error" role="alert">{twoStepError}</p>{/if}
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>Cancel</button>
      <button class="button {confirming === 'off' ? 'danger' : 'primary'}" form="with-password" disabled={busy}>
        {confirming === 'off' ? 'Turn Off' : 'Make New Codes'}
      </button>
    {/snippet}
  </Modal>
{/if}

<style>
  .head { display: flex; flex-direction: column; gap: 6px; margin-bottom: 24px; }
  .cards { display: grid; grid-template-columns: repeat(auto-fit, minmax(320px, 1fr)); gap: 20px; align-items: start; max-width: 960px; }
  .card { display: flex; flex-direction: column; gap: 16px; padding: 24px; border: 1px solid var(--border); border-radius: var(--r-md);
    background: var(--surface); }
  .card h2 { font-size: 17px; }
  .end { display: flex; align-items: center; justify-content: flex-end; gap: 14px; }
  .hint { font-size: 13px; color: var(--text-3); }
  .on { color: var(--online); font-weight: 600; }
  .qr { align-self: center; width: 200px; height: 200px; padding: 8px; border-radius: var(--r-md); background: #fff; }
  .qr :global(svg) { display: block; width: 100%; height: 100%; }
  .codes { display: grid; grid-template-columns: repeat(2, 1fr); gap: 8px 24px; margin: 0; padding: 16px 16px 16px 40px;
    border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface);
    font: 15px ui-monospace, SFMono-Regular, Menlo, monospace; letter-spacing: 0.5px; }
  a.button { align-self: center; text-decoration: none; }
</style>
