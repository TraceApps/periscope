<!-- Your own account, in the app's order: who you are (your photo, name and
     role); how you sign in (email and providers, password, two-step);
     where you're signed in; and what's kept for you (synced connections,
     Wake Routers). One column, so it reads in order. On a phone, name, email
     and password are rows that open their form, as the app's; wider, the
     forms sit in their cards with Save. -->
<script>
  import PageHead from '../lib/PageHead.svelte';
  import Avatar from '../lib/Avatar.svelte';
  import { t } from '../lib/i18n.js';
  import { squarePhoto } from '../lib/picture.js';
  import { api } from '../lib/api.js';
  import Icon from '../lib/Icon.svelte';
  import PasswordInput from '../lib/PasswordInput.svelte';
  import StrengthMeter from '../lib/StrengthMeter.svelte';
  import { server } from '../lib/server.svelte.js';
  import Modal from '../lib/Modal.svelte';
  import Copy from '../lib/Copy.svelte';
  import SignInMethods from '../lib/SignInMethods.svelte';
  import SignedInDevices from '../lib/SignedInDevices.svelte';
  import SyncCard from '../lib/SyncCard.svelte';
  import WakeRoutersCard from '../lib/WakeRoutersCard.svelte';
  import { toast } from '../lib/toast.svelte.js';
  import EditRow from '../lib/EditRow.svelte';
  import { narrow } from '../lib/narrow.svelte.js';

  let { user, onRenamed, onChanged } = $props();

  // A phone's editor open: 'name' or 'password'.
  let editing = $state(null);
  const admin = $derived(user.role === 'admin');

  // Whether this account has a password at all: one made by a sign-in
  // provider has none to change, or to confirm two-step changes with (the
  // app's Account says the same). Taken as yes until the server says.
  let hasPassword = $state(true);
  // Without one, it can be set while this sign-in is fresh (signed in, or
  // in again at the provider, in the last 10 minutes): the server says.
  let fresh = $state(false);
  // Password sign-in on at this server (a password is no use while it's off).
  let passwordLogin = $state(true);
  let providers = $state([]);
  function loadSso() {
    api('GET', '/me/sso').then((info) => {
      hasPassword = info?.has_password !== false;
      fresh = info?.fresh === true;
      passwordLogin = info?.password_login !== false;
      providers = info?.links ?? [];
    }).catch(() => {});
  }
  loadSso();
  // Back from signing in again at the provider.
  if (new URLSearchParams(location.search).has('confirmed')) history.replaceState(null, '', location.pathname);

  // Your photo: picked, cut to a square here, and kept by the server (the
  // app's Account does the same).
  let photoInput = $state();
  let photoBusy = $state(false);
  async function pickPhoto(e) {
    const file = e.currentTarget.files?.[0];
    e.currentTarget.value = '';
    if (!file) return;
    photoBusy = true;
    try {
      let bytes;
      try {
        bytes = await squarePhoto(file);
      } catch {
        toast(t('accountPhotoUnreadable'), { error: true });
        return;
      }
      const res = await fetch('/api/me/picture', { method: 'PUT', body: bytes, credentials: 'same-origin' });
      const r = await res.json().catch(() => ({}));
      if (!res.ok) throw new Error(r.error || t('serverAnswered', { code: res.status }));
      onChanged?.({ picture: r.picture });
      toast(t('accountPhotoSaved'));
    } catch (err) {
      toast(err.message, { error: true });
    } finally {
      photoBusy = false;
    }
  }
  async function removePhoto() {
    photoBusy = true;
    try {
      await api('DELETE', '/me/picture');
      onChanged?.({ picture: null });
      toast(t('accountPhotoRemoved'));
    } catch (err) {
      toast(err.message, { error: true });
    } finally {
      photoBusy = false;
    }
  }

  // svelte-ignore state_referenced_locally
  let name = $state(user.name);
  let nameError = $state('');

  let current = $state('');
  let password = $state('');
  let again = $state('');
  let passwordError = $state('');
  let busy = $state(false);
  let strongEnough = $state(true);

  // A phone's editor (name, password) widened past 760: the form is in its
  // card now, with what was typed, so the dialog goes (two would share the
  // fields' ids and the strength meter).
  $effect(() => { if (!narrow.on) editing = null; });
  // Canceled on a phone: what was typed goes with it (on widening it moved
  // to the card instead).
  function endEditing() {
    if (narrow.on) {
      if (editing === 'name') name = user.name;
      if (editing === 'password') { current = password = again = ''; passwordError = ''; }
    }
    editing = null;
  }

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
      if (confirming === 'off') toast(t('accountTwoStepTurnedOff'));
      confirming = null;
      confirmPassword = '';
      await refresh();
    } catch (err) {
      twoStepError = err.message;
    }
    busy = false;
  }

  function downloadCodes() {
    const text = (server.name ? t('accountRecoveryFileTitleOn', { user: user.username, server: server.name }) : t('accountRecoveryFileTitle', { user: user.username })) + '\n'
      + t('accountRecoveryFileBody') + '\n\n'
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
      toast(t('manageSaved'));
      editing = null;
    } catch (err) {
      nameError = err.message;
    }
    busy = false;
  }

  async function setFirstPassword(e) {
    e.preventDefault();
    passwordError = '';
    if (password !== again) {
      passwordError = t('backupPasswordMismatch');
      return;
    }
    busy = true;
    try {
      await api('POST', '/me/password/first', { password });
      password = again = '';
      editing = null;
      toast(t('accountPasswordSetDone'));
      loadSso();
    } catch (err) {
      passwordError = err.message;
    }
    busy = false;
  }

  async function savePassword(e) {
    e.preventDefault();
    passwordError = '';
    if (password !== again) {
      passwordError = t('backupPasswordMismatch');
      return;
    }
    busy = true;
    try {
      const r = await api('PUT', '/me/password', { current, password });
      current = password = again = '';
      editing = null;
      toast(r.signed_out ? t('accountPasswordChanged') : t('accountPasswordChangedAlone'));
    } catch (err) {
      passwordError = err.message;
    }
    busy = false;
  }
</script>

<PageHead title={t('manageAccount')} intro={user.role === 'admin' ? t('accountIntroAdmin', { username: user.username }) : t('accountIntroMember', { username: user.username })} />

{#snippet nameForm(id)}
  <div class="field">
    <label for={id}>{t('accountNameTitle')}</label>
    <input {id} bind:value={name} autocomplete="name" maxlength="80" required>
  </div>
  {#if nameError}<p class="error" role="alert">{nameError}</p>{/if}
{/snippet}

{#snippet passwordFields()}
  {#if hasPassword}
    <div class="field">
      <label for="current">{t('accountPasswordCurrent')}</label>
      <PasswordInput id="current" bind:value={current} autocomplete="current-password" required />
    </div>
  {/if}
  <div class="field">
    <label for="new">{t('accountPasswordNew')}</label>
    <PasswordInput id="new" bind:value={password} autocomplete="new-password" minlength="10" required />
    <span class="hint">{server.strongPasswords ? t('accountPasswordHintStrong') : t('serverPasswordHint')}</span>
    <StrengthMeter {password} mine={[user.name, user.username]} strong={server.strongPasswords} bind:ok={strongEnough} />
  </div>
  <div class="field">
    <label for="new-again">{t('accountPasswordAgain')}</label>
    <PasswordInput id="new-again" bind:value={again} autocomplete="new-password" required />
  </div>
  {#if passwordError}<p class="error" role="alert">{passwordError}</p>{/if}
{/snippet}

<div class="account">
  <!-- Who you are. -->
  <section class="card panel who-card" aria-label={user.name}>
    <div class="who">
      <button type="button" class="photo-pick" disabled={photoBusy} aria-label={t('accountChangePhoto')} onclick={() => photoInput.click()}>
        <Avatar name={user.name} id={user.id} picture={user.picture} size={64} />
        <span class="badge"><Icon name="camera-plus" size={14} /></span>
        {#if photoBusy}<span class="photo-wait"><span class="spinner" aria-hidden="true"></span></span>{/if}
      </button>
      <div class="who-what">
        <div class="who-name"><span class="me">{user.name}</span>
          <span class="tag-pill" class:accent={admin}>{admin ? t('peopleRoleAdmin') : t('peopleRoleMember')}</span></div>
        <span class="muted small">{server.name ? t('serverAccountOn', { username: user.username, server: server.name }) : user.username}</span>
        <div class="photo-do">
          <button type="button" class="button small" disabled={photoBusy} onclick={() => photoInput.click()}>{t('accountChangePhoto')}</button>
          {#if user.picture}<button type="button" class="button small text remove" disabled={photoBusy} onclick={removePhoto}>{t('accountRemovePhoto')}</button>{/if}
        </div>
      </div>
      <input type="file" accept="image/*" hidden bind:this={photoInput} onchange={pickPhoto}>
    </div>
    {#if narrow.on}
      <div class="rows">
        <EditRow icon="identification-badge" label={t('accountName')} value={user.name} onclick={() => { name = user.name; nameError = ''; editing = 'name'; }} />
      </div>
      <p class="hint">{t('accountNameBody')} {t('accountPhotoBody')}</p>
    {:else}
      <form class="inline" onsubmit={saveName}>
        <div class="field">
          <label for="my-name">{t('accountNameTitle')}</label>
          <div class="with-save">
            <input id="my-name" bind:value={name} autocomplete="name" maxlength="80" required>
            <button class="button primary" disabled={busy || !name.trim() || name.trim() === user.name}>{t('manageSave')}</button>
          </div>
          <span class="hint">{t('accountNameBody')}</span>
        </div>
        {#if nameError}<p class="error" role="alert">{nameError}</p>{/if}
      </form>
    {/if}
  </section>

  <h2 class="section">{t('serverSectionSignIn')}</h2>
  <SignInMethods />

  {#if !hasPassword}
  <section class="card panel">
    <h2>{t('accountPassword')}</h2>
    {#if !passwordLogin}
      <!-- Off on this server: a password couldn't be signed in with. -->
      <p class="muted">{t('accountPasswordNone')} {t('accountPasswordSetOff')}</p>
    {:else if fresh}
      <p class="muted">{t('accountPasswordNone')} {t('accountPasswordSetBody')}</p>
      {#if narrow.on}
        <div class="rows"><EditRow icon="password" label={t('accountPasswordSetTitle')} onclick={() => { passwordError = ''; editing = 'password'; }} /></div>
      {:else}
        <form class="stack" onsubmit={setFirstPassword}>
          {@render passwordFields()}
          <div class="end"><button class="button primary" disabled={busy || !strongEnough}>{t('accountPasswordSetSave')}</button></div>
        </form>
      {/if}
    {:else}
      <p class="muted">{t('accountPasswordNone')} {t('accountPasswordSetBody')}</p>
      <div class="end wrap">
        {#each providers as p (p.id)}
          <a class="button" href="/auth/oidc/{p.id}/start?reauth=1&next=account">{#if p.logo}<img class="logo" src="/sso/{p.logo}.svg" alt="" width="18" height="18" />{/if}{t('accountPasswordSetAgain', { provider: p.name })}</a>
        {/each}
      </div>
    {/if}
  </section>
  {:else if narrow.on}
  <section class="card panel">
    <h2>{t('accountPassword')}</h2>
    <div class="rows"><EditRow icon="password" label={t('accountPasswordChange')} sub={t('accountPasswordBody')} onclick={() => { passwordError = ''; editing = 'password'; }} /></div>
  </section>
  {:else}
  <form class="card panel" onsubmit={savePassword}>
    <h2>{t('accountPassword')}</h2>
    <p class="muted">{t('accountPasswordBody')}</p>
    {@render passwordFields()}
    <div class="end">
      <button class="button primary" disabled={busy || !strongEnough || !current || !password || !again}>{t('accountPasswordChange')}</button>
    </div>
  </form>
  {/if}

  <!-- One row, as the app's: what it is and where it stands, its buttons
       at the end. -->
  <section class="card panel two-step">
    <div class="row">
      <span class="tile" aria-hidden="true"><Icon name="shield-check" size={20} /></span>
      <div class="what">
        <h2>{t('accountTwoStep')}</h2>
        {#if twoStep}
          <p class="muted">{t('accountTwoStepOn', { left: codesLeft })}</p>
        {:else if !hasPassword}
          <p class="muted">{t('accountTwoStepNoPassword')}</p>
        {:else}
          <p class="muted">{t('accountTwoStepOff')}</p>
        {/if}
      </div>
      <div class="acts">
        {#if twoStep}
          <!-- Both are confirmed with the password. Without one, it protects
               nothing: no new codes, and off with a plain question. -->
          {#if hasPassword}<button class="button" type="button" onclick={() => { confirming = 'codes'; twoStepError = ''; }}>{t('accountRecoveryNew')}</button>{/if}
          <button class="button" type="button" onclick={() => { confirming = 'off'; twoStepError = ''; }}>{t('manageTurnOff')}</button>
        {:else if hasPassword}
          <button class="button primary" type="button" onclick={startSetup}>{t('manageTurnOn')}</button>
        {/if}
      </div>
    </div>
    {#if twoStepError && !setup && !confirming}<p class="error" role="alert">{twoStepError}</p>{/if}
  </section>

  <h2 class="section">{t('accountDevices')}</h2>
  <SignedInDevices />

  <h2 class="section">{t('accountSectionData')}</h2>
  <SyncCard />
  <WakeRoutersCard {user} />
</div>

{#if editing === 'name'}
  <Modal title={t('accountNameTitle')} onClose={endEditing}>
    {#snippet children()}
      <form id="name-edit" class="stack" onsubmit={saveName}>
        {@render nameForm('my-name-edit')}
        <span class="hint">{t('accountNameBody')}</span>
      </form>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button primary" form="name-edit" disabled={busy || !name.trim() || name.trim() === user.name}>{t('manageSave')}</button>
    {/snippet}
  </Modal>
{/if}

{#if editing === 'password'}
  <Modal title={hasPassword ? t('accountPasswordChange') : t('accountPasswordSetTitle')} onClose={endEditing}>
    {#snippet children()}
      <form id="password-edit" class="stack" onsubmit={hasPassword ? savePassword : setFirstPassword}>
        {@render passwordFields()}
      </form>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button primary" form="password-edit" disabled={busy || !strongEnough || (hasPassword && !current) || !password || !again}>
        {hasPassword ? t('accountPasswordChange') : t('accountPasswordSetSave')}</button>
    {/snippet}
  </Modal>
{/if}

{#if setup}
  <Modal title={t('accountTwoStepSetup')} onClose={() => { setup = null; twoStepError = ''; }}>
    {#snippet children()}
      <p class="muted">{t('accountTwoStepScan')}</p>
      <div class="qr">{@html setup.qr}</div>
      {#if touch}<a class="button" href={setup.uri}>{t('accountTwoStepOpenApp')}</a>{/if}
      <Copy label={t('accountTwoStepKey')} value={setup.secret} />
      <form id="turn-on" onsubmit={turnOn} class="field">
        <label for="setup-code">{t('serverTwoStepCode')}</label>
        <input id="setup-code" bind:value={setupCode} autocomplete="one-time-code" inputmode="numeric"
          pattern="[0-9 ]*" maxlength="7" placeholder="123456" required>
      </form>
      {#if twoStepError}<p class="error" role="alert">{twoStepError}</p>{/if}
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button primary" form="turn-on" disabled={busy}>{t('accountTwoStepConfirm')}</button>
    {/snippet}
  </Modal>
{/if}

{#if codes}
  <Modal title={t('accountRecoveryTitle')} onClose={() => (codes = null)}>
    {#snippet children()}
      <p class="muted">{t('accountRecoveryBody')}</p>
      <ol class="codes">{#each codes as c (c)}<li>{c}</li>{/each}</ol>
      <div class="end">
        <button class="button" type="button" onclick={() => navigator.clipboard?.writeText(codes.join('\n')).then(() => toast(t('manageCopied')), () => toast(t('accountRecoveryCopyFailed'), { error: true }))}><Icon name="copy" size={18} />{t('manageCopy')}</button>
        <button class="button" type="button" onclick={downloadCodes}><Icon name="download-simple" size={18} />{t('filesDownload')}</button>
      </div>
    {/snippet}
    {#snippet footer(close)}
      <button class="button primary" type="button" onclick={close}>{t('manageDone')}</button>
    {/snippet}
  </Modal>
{/if}

{#if confirming}
  <Modal title={confirming === 'off' ? t('accountTwoStep') : t('accountRecoveryNew')}
    onClose={() => { confirming = null; confirmPassword = ''; twoStepError = ''; }}>
    {#snippet children()}
      <p class="muted">
        {confirming === 'off' ? (hasPassword ? t('accountTurnOffAsk') : t('accountTwoStepOffNoPassword')) : t('accountRecoveryAsk')}
      </p>
      <form id="with-password" onsubmit={withPassword} class="field">
        {#if hasPassword}
          <label for="confirm-password">{t('accountPassword')}</label>
          <PasswordInput id="confirm-password" bind:value={confirmPassword} autocomplete="current-password" required />
        {/if}
      </form>
      {#if twoStepError}<p class="error" role="alert">{twoStepError}</p>{/if}
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button {confirming === 'off' ? 'danger' : 'primary'}" form="with-password" disabled={busy}>
        {confirming === 'off' ? t('manageTurnOff') : t('accountRecoveryNew')}
      </button>
    {/snippet}
  </Modal>
{/if}

<style>
  .account { display: flex; flex-direction: column; gap: var(--s4); max-width: 760px; }
  .section { margin: var(--s4) var(--s1) 0; font-size: var(--fs-title); font-weight: 700; }
  .who { display: flex; align-items: center; gap: var(--s4); }
  .who-what { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
  .who-name { display: flex; align-items: center; gap: var(--s2); flex-wrap: wrap; }
  .me { font-size: var(--fs-title); font-weight: 700; overflow-wrap: anywhere; }
  .small { font-size: var(--fs-meta); }
  .photo-do { margin-top: var(--s2); }
  .inline { padding-top: var(--s4); border-top: 1px solid var(--border); }
  .with-save { display: flex; gap: var(--s3); }
  .with-save input { flex: 1; min-width: 0; }
  .stack { display: flex; flex-direction: column; gap: var(--s4); }
  /* A phone's rows, edge to edge in their card, as the app's groups. */
  .rows { margin: 0 calc(-1 * var(--s5)); border-top: 1px solid var(--border); }
  .rows:not(:last-child) { border-bottom: 1px solid var(--border); }
  /* Last in its card: to its foot, as the app's group rows. */
  .rows:last-child { margin-bottom: calc(-1 * var(--s5)); border-radius: 0 0 var(--r-md) var(--r-md); overflow: hidden; }
  :global(:root[data-compact]) .rows { margin-inline: -18px; }
  :global(:root[data-compact]) .rows:last-child { margin-bottom: calc(-1 * var(--s4)); }

  .card h2 { font-size: var(--fs-name); }
  .end { display: flex; align-items: center; justify-content: flex-end; gap: 14px; }
  .end.wrap { flex-wrap: wrap; }
  .end.wrap .button { display: inline-flex; align-items: center; gap: var(--s2); }
  .hint { font-size: var(--fs-meta); color: var(--text-3); }
  .qr { align-self: center; width: 200px; height: 200px; padding: var(--s2); border-radius: var(--r-md); background: #fff; }
  .qr :global(svg) { display: block; width: 100%; height: 100%; }
  .codes { display: grid; grid-template-columns: repeat(2, 1fr); gap: var(--s2) var(--s5); margin: 0; padding: var(--s4) var(--s4) var(--s4) 40px;
    border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface);
    font: 15px ui-monospace, SFMono-Regular, Menlo, monospace; letter-spacing: 0.5px; }
  a.button { align-self: center; text-decoration: none; }
  .photo-pick { position: relative; padding: 0; border: 0; border-radius: 50%; background: none; cursor: pointer; }
  .photo-pick:focus-visible { outline: 2px solid var(--accent); outline-offset: 3px; }
  .photo-wait { position: absolute; inset: 0; display: flex; align-items: center; justify-content: center;
    border-radius: 50%; background: color-mix(in srgb, var(--surround, #000) 45%, transparent); }
  .badge { position: absolute; right: -2px; bottom: -2px; display: inline-flex; align-items: center; justify-content: center; width: 28px; height: 28px;
    border-radius: 50%; background: var(--accent-fill); color: var(--on-accent); border: 2px solid var(--surface); }
  .photo-do { display: flex; gap: var(--s2); flex-wrap: wrap; }
  /* Red, as the app's: it takes something away. */
  .photo-do .remove, .photo-do .remove:hover { color: var(--danger); }
  .two-step { padding: var(--s3) var(--s4); gap: var(--s2); }
  .two-step .row { display: flex; align-items: center; gap: var(--s3); flex-wrap: wrap; }
  .two-step .tile { display: inline-flex; align-items: center; justify-content: center; flex: none; width: 36px; height: 36px;
    border-radius: var(--r-sm); background: var(--high); color: var(--text-2); }
  .two-step .what { display: flex; flex-direction: column; gap: 2px; min-width: 0; flex: 1 1 220px; }
  .two-step .what h2 { margin: 0; font-size: var(--fs-body); font-weight: 600; }
  .two-step .what p { margin: 0; font-size: var(--fs-meta); }
  .two-step .acts { display: flex; gap: var(--s2); flex-wrap: wrap; margin-left: auto; }
  @media (max-width: 599px) { .two-step .acts { width: 100%; justify-content: flex-end; } }
</style>
