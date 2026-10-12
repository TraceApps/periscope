<!-- Adding or changing a single sign-on provider (OpenID Connect). The
     server asks the provider for its details when it's saved, so a wrong
     address says so here. onClose(true) once it's saved or removed. -->
<script>
  import Select from './Select.svelte';
  import { t } from './i18n.js';
  import { api } from './api.js';
  import Copy from './Copy.svelte';
  import Modal from './Modal.svelte';
  import PasswordInput from './PasswordInput.svelte';

  let { provider = null, redirectUrl, onClose } = $props();

  // What each usually looks like, so an address isn't made up from nothing.
  const PRESETS = [
    ['Authelia', 'https://auth.example.com'],
    ['Authentik', 'https://authentik.example.com/application/o/periscope/'],
    ['Auth0', 'https://YOUR-TENANT.auth0.com/'],
    ['Google', 'https://accounts.google.com'],
    ['Keycloak', 'https://keycloak.example.com/realms/YOUR-REALM'],
    ['Pocket ID', 'https://pocket-id.example.com'],
    ['Another', 'https://'],
  ];

  const editing = provider !== null;
  let preset = $state(editing ? '' : 'Authentik');
  let name = $state(provider?.name ?? 'Authentik');
  let issuer = $state(provider?.issuer ?? '');
  let clientId = $state(provider?.client_id ?? '');
  let clientSecret = $state('');
  let scopes = $state(provider?.scopes ?? 'openid profile email');
  let linkByEmail = $state(provider?.link_by_email ?? true);
  let autoRegister = $state(provider?.auto_register ?? false);
  let adminClaim = $state(provider?.admin_claim ?? '');
  let adminValue = $state(provider?.admin_value ?? '');
  let enabled = $state(provider?.enabled ?? true);
  let busy = $state(false);
  let error = $state('');
  let done = false;
  let confirmRemove = $state(false);

  const example = $derived(PRESETS.find(([n]) => n === preset)?.[1] ?? 'https://');

  function pick(v) {
    preset = v;
    // The button says the provider's name, until it's been changed.
    if (PRESETS.some(([n]) => n === name) || !name.trim()) name = preset === 'Another' ? '' : preset;
  }

  async function save(close) {
    busy = true;
    error = '';
    try {
      const body = {
        name, issuer, client_id: clientId, client_secret: clientSecret, scopes,
        link_by_email: linkByEmail, auto_register: autoRegister, admin_claim: adminClaim, admin_value: adminValue, enabled,
      };
      if (editing) await api('PUT', `/oidc/providers/${provider.id}`, body);
      else await api('POST', '/oidc/providers', body);
      done = true;
      close();
    } catch (e) {
      error = e.message;
    }
    busy = false;
  }

  async function remove(close) {
    busy = true;
    try {
      await api('DELETE', `/oidc/providers/${provider.id}`);
      done = true;
      close();
    } catch (e) {
      error = e.message;
    }
    busy = false;
  }
</script>

<Modal title={editing ? 'Edit Provider' : 'Add a Sign-In Provider'} onClose={() => onClose(done)}>
  {#snippet children()}
    <p class="muted">Register Periscope with the provider first, with this as its redirect address:</p>
    <Copy label="Redirect Address" value={redirectUrl} />

    {#if !editing}
      <div class="field">
        <label for="sso-preset">Provider</label>
        <Select id="sso-preset" value={preset} onchange={pick} options={PRESETS.map(([n]) => ({ value: n, label: n }))} />
      </div>
    {/if}
    <div class="field">
      <label for="sso-name">Name (on the Button)</label>
      <input id="sso-name" bind:value={name} maxlength="40" placeholder="Authentik" required>
      <span class="hint">People see "Sign in with {name || '…'}".</span>
    </div>
    <div class="field">
      <label for="sso-issuer">Issuer Address</label>
      <input id="sso-issuer" bind:value={issuer} placeholder={example} autocomplete="off" spellcheck="false" required>
      <span class="hint">The provider's address, as it names itself. Periscope finds the rest at that address + /.well-known/openid-configuration.</span>
    </div>
    <div class="field">
      <label for="sso-id">Client ID</label>
      <input id="sso-id" bind:value={clientId} autocomplete="off" spellcheck="false" required>
    </div>
    <div class="field">
      <label for="sso-secret">Client Secret</label>
      <PasswordInput id="sso-secret" bind:value={clientSecret} autocomplete="new-password"
        placeholder={editing ? 'Leave empty to keep it' : ''} required={!editing} />
    </div>

    <label class="row">
      <input type="checkbox" role="switch" class="toggle" bind:checked={linkByEmail}>
      <span><b>{t('adminSsoLinkByEmail')}</b>
        <span class="hint">When the provider says an address is verified and it's one person's here (Account), they're signed in as them.</span></span>
    </label>
    <label class="row">
      <input type="checkbox" role="switch" class="toggle" bind:checked={autoRegister}>
      <span><b>{t('adminSsoAutoRegister')}</b>
        <span class="hint">Anyone the provider lets in gets a member account, with no password. Leave it off to add people yourself.</span></span>
    </label>

    <details>
      <summary>More</summary>
      <div class="more">
        <div class="field">
          <label for="sso-scopes">Scopes</label>
          <input id="sso-scopes" bind:value={scopes} autocomplete="off" spellcheck="false">
        </div>
        <div class="two">
          <div class="field">
            <label for="sso-claim">Make Admins by Claim</label>
            <input id="sso-claim" bind:value={adminClaim} placeholder="groups" autocomplete="off" spellcheck="false">
          </div>
          <div class="field">
            <label for="sso-value">When It Has</label>
            <input id="sso-value" bind:value={adminValue} placeholder="periscope-admins" autocomplete="off" spellcheck="false">
          </div>
        </div>
        <span class="hint">People it matches are made admins. They're never made members again by it, so the provider can't lock the last admin out.</span>
        <label class="row">
          <input type="checkbox" role="switch" class="toggle" bind:checked={enabled}>
          <span><b>On</b><span class="hint">Off hides its button, and keeps everything else.</span></span>
        </label>
      </div>
    </details>

    {#if error}<p class="error" role="alert">{error}</p>{/if}
  {/snippet}
  {#snippet footer(close)}
    {#if editing && confirmRemove}
      <span class="ask left">Remove this sign-in?</span>
      <button class="button text" type="button" onclick={() => (confirmRemove = false)}>Keep It</button>
      <button class="button danger" type="button" disabled={busy} onclick={() => remove(close)}>Remove It</button>
    {:else}
      {#if editing}
        <button class="button danger-text left" type="button" onclick={() => (confirmRemove = true)}>Remove</button>
      {/if}
      <button class="button text" type="button" onclick={close}>Cancel</button>
      <button class="button primary" type="button" disabled={busy || !name.trim() || !issuer.trim() || !clientId.trim() || (!editing && !clientSecret.trim())}
        onclick={() => save(close)}>{editing ? 'Save' : 'Add Provider'}</button>
    {/if}
  {/snippet}
</Modal>

<style>
  .field { display: flex; flex-direction: column; gap: 8px; font-size: 13px; font-weight: 600; }
  .hint { display: block; font-size: 13px; font-weight: 400; color: var(--text-3); }
  /* The switch on the right, as everywhere (the app's too). */
  .row { display: flex; flex-direction: row-reverse; justify-content: space-between; gap: 14px; align-items: flex-start; cursor: pointer; font-size: 14px; }
  .row .toggle { margin-top: 2px; }
  details { border-top: 1px solid var(--border); padding-top: 12px; }
  summary { cursor: pointer; font-weight: 600; font-size: 14px; color: var(--text-2); }
  .more { display: flex; flex-direction: column; gap: 14px; margin-top: 14px; }
  .two { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 12px; }
  .left { margin-right: auto; }
  .ask { font-size: 14px; font-weight: 600; }
  @media (max-width: 520px) { .two { grid-template-columns: minmax(0, 1fr); } }
</style>
