<!-- An invite link (someone new makes their account) or a reset link (a
     new password), opened by whoever it was sent to: no sign-in. -->
<script>
  import { t } from '../lib/i18n.js';
  import Spinner from '../lib/Spinner.svelte';
  import { api } from '../lib/api.js';
  import { until } from '../lib/time.js';
  import PasswordInput from '../lib/PasswordInput.svelte';
  import PlainHttpNote from '../lib/PlainHttpNote.svelte';
  import StrengthMeter from '../lib/StrengthMeter.svelte';
  import { server } from '../lib/server.svelte.js';
  import AuthCard from './AuthCard.svelte';

  let { token } = $props();
  let info = $state(null);
  let problem = $state('');
  let name = $state('');
  let username = $state('');
  let password = $state('');
  let error = $state('');
  let busy = $state(false);
  // Strong enough for this server's policy (StrengthMeter).
  let strongEnough = $state(true);

  $effect(() => {
    api('GET', `/invite/${encodeURIComponent(token)}`)
      .then((i) => (info = i))
      .catch((e) => (problem = e.status === 404 ? t('inviteLinkBad') : e.message));
  });

  const reset = $derived(info?.kind === 'reset');
  let signIn = $state(false);

  async function submit(e) {
    e.preventDefault();
    error = '';
    busy = true;
    try {
      const r = await api('POST', `/invite/${encodeURIComponent(token)}`, reset ? { password } : { name, username, password });
      // Two-step verification: the password is set, and it's signed in
      // with, code and all. Said here, as the app does.
      if (r?.sign_in) { signIn = true; busy = false; return; }
      // Signed in: on to the server's own pages.
      location.replace('/');
    } catch (err) {
      error = err.message;
      busy = false;
    }
  }
</script>

{#if signIn}
  <AuthCard title={t('serverLinkResetDoneTitle')} lead={t('serverLinkResetSignIn')}>
    <a class="button primary" href="/">{t('serverSignIn')}</a>
  </AuthCard>
{:else if problem}
  <AuthCard title={t('joinLinkBadTitle')} lead={problem} />
{:else if !info}
  <Spinner center />
{:else if info.used}
  <AuthCard title={t('joinUsedTitle')} lead={t('serverLinkUsed', { by: info.by })}>
    <a class="button" href="/">{t('inviteGoToSignIn')}</a>
  </AuthCard>
{:else if !info.usable}
  <AuthCard title={t('joinExpiredTitle')} lead={t('serverLinkExpired', { by: info.by })} />
{:else}
  <AuthCard
    title={reset ? t('serverLinkResetTitle') : t('inviteJoinTitle')}
    lead={reset
      ? t('serverLinkResetBody', { person: info.person })
      : info.role === 'admin'
        ? t('inviteInvitedAdminBody', { by: info.by })
        : t('serverLinkInvitedBody', { by: info.by })}>
    <form onsubmit={submit} style="display: flex; flex-direction: column; gap: 16px">
      {#if !reset}
        <div class="field">
          <label for="name">{t('serverYourName')}</label>
          <input id="name" bind:value={name} autocomplete="name" maxlength="80" required>
        </div>
        <div class="field">
          <label for="username">{t('serverUsername')}</label>
          <input id="username" bind:value={username} autocomplete="username" autocapitalize="off" maxlength="40" required>
        </div>
      {/if}
      <div class="field">
        <label for="password">{reset ? t('serverNewPassword') : t('serverPasswordLabel')}</label>
        <PasswordInput id="password" bind:value={password} autocomplete="new-password" minlength="10" required />
        <span class="hint">{server.strongPasswords ? t('accountPasswordHintStrong') : t('serverPasswordHint')}</span>
        <StrengthMeter {password} mine={[name, username, info.person]} strong={server.strongPasswords} bind:ok={strongEnough} />
      </div>
      <PlainHttpNote />
      {#if error}<p class="error" role="alert">{error}</p>{/if}
      <button class="button primary" disabled={busy || !strongEnough}>{reset ? t('serverLinkSetPassword') : t('serverLinkCreateAccount')}</button>
      <p class="hint">{t('joinWorksOnce', { expires: until(info.expires) })}</p>
    </form>
  </AuthCard>
{/if}

<style>
  .hint { font-size: var(--fs-meta); color: var(--text-3); }
</style>
