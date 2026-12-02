<!-- How to sign in to an SSH host, typed each time (the terminal's and the
     files' card): the username, a password or a private key (pasted, or read
     from a file), and the host's key to trust the first time or when it has
     changed. Nothing is kept here; the page that holds it decides what to
     do with what's typed. -->
<script>
  import PasswordInput from './PasswordInput.svelte';
  import { t } from './i18n.js';
  import HostKeyAsk from './HostKeyAsk.svelte';
  import Icon from './Icon.svelte';
  import { readKeyFile } from './keyfile.js';
  import { toast } from './toast.svelte.js';

  // ask: the host key in question ({ fingerprint, changed, previous }), or
  // null; asked about in its own dialog. endpoint: where, for its words.
  // extra: more buttons beside Connect (Wake and Connect, say).
  let {
    username = $bindable(''), method = $bindable('password'), password = $bindable(''), key = $bindable(''), passphrase = $bindable(''),
    ask = null, endpoint = '', error = '', idPrefix = 's', submitLabel = t('commonConnect'), trustLabel = '', busy = false,
    note = t('sshNothingKept'),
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
    <!-- A new question (another key) is a new dialog. -->
    {#key ask.fingerprint}<HostKeyAsk {ask} {endpoint} {trustLabel} {busy} {onTrust} {onDistrust} />{/key}
  {/if}
  <div class="field"><label for="{idPrefix}-user">{t('editorUsername')}</label><input id="{idPrefix}-user" bind:value={username} autocapitalize="off" autocomplete="username" required></div>
  <div class="seg" role="group" aria-label={t('sshSignInWith')}>
    <button type="button" class:on={method === 'password'} aria-pressed={method === 'password'} onclick={() => (method = 'password')}>{t('editorPassword')}</button>
    <button type="button" class:on={method === 'key'} aria-pressed={method === 'key'} onclick={() => (method = 'key')}>{t('keysPrivateKey')}</button>
  </div>
  {#if method === 'password'}
    <div class="field"><label for="{idPrefix}-pass">{t('editorPassword')}</label><PasswordInput id="{idPrefix}-pass" bind:value={password} autocomplete="current-password" /></div>
  {:else}
    <div class="field">
      <label for="{idPrefix}-key">{t('keysPrivateKey')}</label>
      <textarea id="{idPrefix}-key" rows="6" bind:value={key} placeholder="-----BEGIN OPENSSH PRIVATE KEY-----" spellcheck="false" autocomplete="off"></textarea>
      <input class="hidden-file" type="file" bind:this={keyFile} onchange={chooseKey} tabindex="-1" aria-hidden="true">
      <button class="button key-file" type="button" onclick={() => keyFile?.click()}><Icon name="file-arrow-up" size={18} />{t('sshChooseKeyFile')}</button>
    </div>
    <div class="field"><label for="{idPrefix}-phrase">{t('sshPassphraseOptional')}</label><PasswordInput id="{idPrefix}-phrase" bind:value={passphrase} autocomplete="off" /></div>
  {/if}
  <span class="muted small">{note}</span>
  {#if error}<p class="error" role="alert">{error}</p>{/if}
  <div class="row" class:end={plain}>{#if onCancel}<button class="button text" type="button" onclick={onCancel}>{t('commonCancel')}</button>{/if}<button class="button primary" disabled={busy}>{submitLabel}</button>{#if extra}{@render extra()}{/if}</div>
</form>

<style>
  .card { display: flex; flex-direction: column; gap: 14px; max-width: 520px; padding: var(--s5); border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); }
  .card.plain { max-width: none; padding: 0; border: 0; border-radius: 0; background: none; }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: var(--fs-meta); font-weight: 600; }
  .field textarea { font-family: var(--mono); font-size: var(--fs-meta); }
  .seg { display: inline-flex; border: 1px solid var(--border-strong); border-radius: var(--r-md); overflow: hidden; align-self: flex-start; }
  .seg button { padding: var(--s2) 14px; border: 0; background: transparent; color: var(--text-2); font: inherit; cursor: pointer; }
  @media (pointer: coarse) { .seg button { min-height: var(--min-tap); } }
  .seg button.on { background: var(--accent-soft, var(--high)); color: var(--accent); font-weight: 600; }
  .row { display: flex; gap: var(--s2); flex-wrap: wrap; }
  .row.end { justify-content: flex-end; }
  .small { font-size: var(--fs-meta); }
  .key-file { align-self: flex-start; }
  .hidden-file { display: none; }
</style>
