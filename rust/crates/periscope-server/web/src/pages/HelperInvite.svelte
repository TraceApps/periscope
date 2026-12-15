<!-- Opens an Invite a Helper link pasted in (Help Someone's "I Have a
     Helper Invite"), as the app's HelperInviteDialog: checked without being
     used, then its session opens and the offer uses it; the person being
     helped is asked to allow them first. Another server's link is opened
     as it is (the browser goes there, signing in first if need be). -->
<script>
  import { t } from '../lib/i18n.js';
  import { api } from '../lib/api.js';
  import Modal from '../lib/Modal.svelte';
  import { helperInvite, inviteOutcome, sameServer } from '../lib/helper-invite.js';
  import { openSession } from '../lib/pwa.js';

  import { onDestroy } from 'svelte';

  let { onClose } = $props();
  // Closed while checking (Cancel, the X, Escape): nothing opens after.
  let closed = false;
  onDestroy(() => (closed = true));

  // asking, checking, gone or error.
  let step = $state('asking');
  let text = $state('');
  let link = null;
  let error = $state('');

  function open(close) {
    const found = helperInvite(text);
    if (!found) {
      error = t('helperInviteLinkBad');
      return;
    }
    link = found;
    check(close);
  }

  async function check(close) {
    const { base, id, code } = link;
    if (!sameServer(base, [location.origin])) {
      openSession(`${base}/connect/${id}?invite=${encodeURIComponent(code)}`);
      close();
      return;
    }
    step = 'checking';
    error = '';
    try {
      await api('GET', `/devices/${id}/invited?invite=${encodeURIComponent(code)}`);
      if (closed) return;
      openSession(`/connect/${id}?invite=${encodeURIComponent(code)}`, id);
      close();
    } catch (e) {
      if (closed) return;
      step = inviteOutcome({ status: e.status ?? null, missing: false }) === 'gone' ? 'gone' : 'error';
      error = e.message;
    }
  }
</script>

<Modal title={step === 'gone' ? t('helperInviteBadTitle') : t('helperInviteTitle')} {onClose}>
  {#snippet children(close)}
    {#if step === 'asking'}
      <p class="muted">{t('helperInviteBody')}</p>
      <form class="field" onsubmit={(e) => { e.preventDefault(); if (text.trim()) open(close); }}>
        <label for="helper-invite-link">{t('serverLinkField')}</label>
        <input id="helper-invite-link" type="url" inputmode="url" autocomplete="off" spellcheck="false" placeholder="https://remote.example.com/connect/…"
          bind:value={text} oninput={() => (error = '')} aria-invalid={error ? 'true' : undefined} aria-describedby={error ? 'helper-invite-error' : undefined}>
        {#if error}<p class="error" id="helper-invite-error" role="alert">{error}</p>{/if}
      </form>
    {:else if step === 'checking'}
      <div class="waiting" role="status"><span class="spinner small" aria-hidden="true"></span>{t('helperInviteChecking')}</div>
    {:else if step === 'gone'}
      <p>{t('helperInviteGone')}</p>
    {:else}
      <p class="error" role="alert">{error}</p>
    {/if}
  {/snippet}
  {#snippet footer(close)}
    {#if step === 'gone'}
      <button class="button primary" type="button" onclick={close}>{t('helpClose')}</button>
    {:else}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      {#if step === 'asking'}
        <button class="button primary" type="button" disabled={!text.trim()} onclick={() => open(close)}>{t('helperInviteOpen')}</button>
      {:else if step === 'error'}
        <button class="button primary" type="button" onclick={() => check(close)}>{t('commonTryAgain')}</button>
      {/if}
    {/if}
  {/snippet}
</Modal>

<style>
  /* A grey pill with a spinner, as the app's (and Help Someone's). */
  .waiting { display: flex; align-items: center; gap: var(--s3); padding: var(--s3) 14px; border-radius: var(--r-md);
    background: var(--canvas); color: var(--text-2); font-size: var(--fs-body); }
  .waiting .spinner { flex: none; }
  form.field { margin: 0; }
</style>
