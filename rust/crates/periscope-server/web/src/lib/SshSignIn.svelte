<!-- How to sign in to an SSH host, typed each time (the terminal's and the
     files' card): the username, a password or a private key (pasted, or read
     from a file), and the host's key to trust the first time or when it has
     changed. Nothing is kept here; the page that holds it decides what to
     do with what's typed. -->
<script>
  import PasswordInput from './PasswordInput.svelte';
  import Icon from './Icon.svelte';
  import { readKeyFile } from './keyfile.js';
  import { toast } from './toast.svelte.js';

  // ask: the host key in question ({ fingerprint, changed }), or null.
  // extra: more buttons beside Connect (Wake and Connect, say).
  let {
    username = $bindable(''), method = $bindable('password'), password = $bindable(''), key = $bindable(''), passphrase = $bindable(''),
    ask = null, error = '', idPrefix = 's', submitLabel = 'Connect', trustLabel = 'Trust and Connect', busy = false,
    note = "Nothing you type here is saved. It goes to the server only to sign in.",
    // plain: inside a dialog, which is its card already.
    plain = false,
    onSubmit, onTrust, onDistrust, onCancel = null, extra,
  } = $props();
  let keyFile = $state();

  async function chooseKey(e) {
    const file = e.currentTarget.files?.[0];
    e.currentTarget.value = '';
    try {
      const text = await readKeyFile(file);
      if (text) key = text;
    } catch (err) {
      toast(err.message, { error: true });
    }
  }
</script>

<form class="card" class:plain onsubmit={(e) => { e.preventDefault(); onSubmit(); }}>
  {#if ask}
    <div class="warn" role="alert">
      <b>{ask.changed ? "This host's key has changed." : 'A new host key.'}</b>
      <span>{ask.changed ? 'It could be a reinstall, or someone in the way. Only trust it if you know why.' : 'This is the first time here. Check the fingerprint if you can.'}</span>
      <code>{ask.fingerprint}</code>
      <div class="row">
        <button class="button" type="button" onclick={onDistrust}>Don't Trust</button>
        <button class="button primary" type="button" disabled={busy} onclick={() => onTrust(ask.fingerprint)}>{trustLabel}</button>
      </div>
    </div>
  {/if}
  <div class="field"><label for="{idPrefix}-user">Username</label><input id="{idPrefix}-user" bind:value={username} autocapitalize="off" autocomplete="username" required></div>
  <div class="seg" role="group" aria-label="Sign in with">
    <button type="button" class:on={method === 'password'} aria-pressed={method === 'password'} onclick={() => (method = 'password')}>Password</button>
    <button type="button" class:on={method === 'key'} aria-pressed={method === 'key'} onclick={() => (method = 'key')}>Private Key</button>
  </div>
  {#if method === 'password'}
    <div class="field"><label for="{idPrefix}-pass">Password</label><PasswordInput id="{idPrefix}-pass" bind:value={password} autocomplete="current-password" /></div>
  {:else}
    <div class="field">
      <label for="{idPrefix}-key">Private Key</label>
      <textarea id="{idPrefix}-key" rows="6" bind:value={key} placeholder="-----BEGIN OPENSSH PRIVATE KEY-----" spellcheck="false" autocomplete="off"></textarea>
      <input class="hidden-file" type="file" bind:this={keyFile} onchange={chooseKey} tabindex="-1" aria-hidden="true">
      <button class="button key-file" type="button" onclick={() => keyFile?.click()}><Icon name="upload-file" size={18} />Choose Key File</button>
    </div>
    <div class="field"><label for="{idPrefix}-phrase">Passphrase (If It Has One)</label><PasswordInput id="{idPrefix}-phrase" bind:value={passphrase} autocomplete="off" /></div>
  {/if}
  <span class="muted small">{note}</span>
  {#if error}<p class="error" role="alert">{error}</p>{/if}
  <div class="row" class:end={plain}>{#if onCancel}<button class="button text" type="button" onclick={onCancel}>Cancel</button>{/if}<button class="button primary" disabled={busy}>{submitLabel}</button>{#if extra}{@render extra()}{/if}</div>
</form>

<style>
  .card { display: flex; flex-direction: column; gap: 14px; max-width: 520px; padding: 24px; border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); }
  .card.plain { max-width: none; padding: 0; border: 0; border-radius: 0; background: none; }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: 13px; font-weight: 600; }
  .field textarea { font-family: var(--mono); font-size: 12.5px; }
  .seg { display: inline-flex; border: 1px solid var(--border-strong); border-radius: var(--r-md); overflow: hidden; align-self: flex-start; }
  .seg button { padding: 8px 14px; border: 0; background: transparent; color: var(--text-2); font: inherit; cursor: pointer; }
  .seg button.on { background: var(--accent-soft, var(--high)); color: var(--accent); font-weight: 600; }
  .warn { display: flex; flex-direction: column; gap: 8px; padding: 14px; border: 1px solid var(--asleep, #c80); border-radius: var(--r-md); }
  .warn code { font-size: 12.5px; overflow-wrap: anywhere; }
  .row { display: flex; gap: 8px; flex-wrap: wrap; }
  .row.end { justify-content: flex-end; }
  .small { font-size: 13px; }
  .key-file { align-self: flex-start; }
  .hidden-file { display: none; }
</style>
