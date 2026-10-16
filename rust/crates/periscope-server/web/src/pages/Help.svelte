<!-- A help link, opened by the person being helped: no sign-in, nothing
     installed. They run one command, allow their helper in when their
     computer asks, and close it when they're done. At /help alone, they
     type the nine-digit code their helper read out, and it's the same. -->
<script>
  import { t } from '../lib/i18n.js';
  import Spinner from '../lib/Spinner.svelte';
  import { api } from '../lib/api.js';
  import Copy from '../lib/Copy.svelte';
  import Icon from '../lib/Icon.svelte';
  import Logo from '../lib/Logo.svelte';
  import { server } from '../lib/server.svelte.js';
  import { REPO } from '../lib/support.js';

  let { token: given } = $props();
  let token = $state(given);
  let info = $state(null);
  let error = $state('');

  $effect(() => {
    if (!token) return;
    api('GET', `/join/${encodeURIComponent(token)}`)
      .then((i) => (info = i))
      .catch((e) => (error = e.status === 404 ? 'missing' : e.message));
  });

  // The code, as it's typed: digits only, in threes.
  let code = $state('');
  let codeError = $state('');
  let checking = $state(false);
  const digits = $derived(code.replace(/\D/g, '').slice(0, 9));
  function typed(e) {
    codeError = '';
    const d = e.target.value.replace(/\D/g, '').slice(0, 9);
    code = d.match(/.{1,3}/g)?.join(' ') ?? '';
  }
  async function useCode(e) {
    e.preventDefault();
    checking = true;
    codeError = '';
    try {
      const r = await api('POST', '/help-code', { code: digits });
      // Its own address now, so a reload stays here.
      history.replaceState(null, '', `/help/${r.token}`);
      token = r.token;
    } catch (err) {
      codeError = err.message;
    }
    checking = false;
  }

  const command = $derived(`curl -fsSL ${location.origin}/help/${token}/run.sh | sh`);
  const ua = navigator.userAgent;
  const linux = /Linux|X11|CrOS/.test(ua) && !/Android/.test(ua);
  // An Android phone gets help through the app (Get Help), which this link
  // opens.
  const android = /Android/.test(ua);
  const appLink = $derived(`periscope://help?link=${encodeURIComponent(`${location.origin}/help/${token}`)}`);
</script>

<main>
  <div class="brand">
    <Logo size={36} /><span>Periscope</span>
    {#if server.name}<span class="server">{server.name}</span>{/if}
  </div>
  <section class="card">
    {#if !token}
      <h1>{t('helpGetHelpTitle')}</h1>
      <p class="muted">{t('helpTypeCode')}</p>
      <form class="code" onsubmit={useCode}>
        <input aria-label={t('helpCodeField')} inputmode="numeric" autocomplete="one-time-code" placeholder="000 000 000" value={code}
          oninput={typed}>
        <button class="button primary" disabled={checking || digits.length < 9}>{t('commonContinue')}</button>
      </form>
      {#if codeError}<p class="error" role="alert">{codeError}</p>{/if}
    {:else if error === 'missing' || (info && !info.help)}
      <h1>{t('joinLinkBadTitle')}</h1>
      <p class="muted">{t('helpLinkBadBody')}</p>
    {:else if error}
      <p class="error" role="alert">{error}</p>
    {:else if !info}
      <Spinner />
    {:else if info.used}
      <h1>{t('joinUsedTitle')}</h1>
      <p class="muted">{t('helpUsedBody', { inviter: info.inviter })}</p>
    {:else if !info.usable}
      <h1>{t('joinExpiredTitle')}</h1>
      <p class="muted">{t('helpExpiredBody', { inviter: info.inviter })}</p>
    {:else}
      <h1>{t('helpFromTitle', { inviter: info.inviter })}</h1>
      <p class="muted">{android ? t('helpPhoneBody', { inviter: info.inviter }) : t('helpFromBody', { inviter: info.inviter })}</p>

      {#if android}
        <div class="step">
          <span class="n">1</span>
          <p>{t('helpPhoneStepApp')}</p>
        </div>
        <!-- From this server when it has the app (Deploy lists it), so no
             account anywhere is needed; otherwise from its releases. -->
        {#if info.android_app}
          <a class="button" href="/downloads/periscope-android.apk" download="Periscope.apk"><Icon name="download-simple" />{t('helpPhoneGetApp')}</a>
          <p class="hint">{t('helpPhoneInstallHint')}</p>
        {:else}
          <a class="button" href="{REPO}/releases/latest" target="_blank" rel="noopener"><Icon name="download-simple" />{t('helpPhoneGetApp')}</a>
        {/if}
        <div class="step">
          <span class="n">2</span>
          <p>{t('helpPhoneStepOpen')}</p>
        </div>
        <a class="button primary" href={appLink}>{t('helpPhoneOpen')}</a>
        <div class="step">
          <span class="n">3</span>
          <p>{t('helpPhoneStepAllow', { inviter: info.inviter })}</p>
        </div>
        <div class="step">
          <span class="n">4</span>
          <p>{t('helpPhoneStepStop', { inviter: info.inviter })}</p>
        </div>
      {:else if linux}
        <div class="step">
          <span class="n">1</span>
          <p>{t('helpStepTerminal')}</p>
        </div>
        <Copy label={t('helpCommandField')} value={command} />
        <div class="step">
          <span class="n">2</span>
          <p>{t('helpStepAllow', { inviter: info.inviter })}</p>
        </div>
        <div class="step">
          <span class="n">3</span>
          <p>{t('helpStepClose', { inviter: info.inviter })}</p>
        </div>
      {:else}
        <div class="note">
          <Icon name="terminal" />
          <p>{t('helpLinuxOnly')}</p>
        </div>
      {/if}
      <p class="hint">{t('helpWorksOnceHour')}</p>
    {/if}
  </section>
</main>

<style>
  main { min-height: 100%; display: flex; flex-direction: column; align-items: center; gap: 28px; padding: 56px var(--s4); }
  .brand { display: flex; align-items: center; gap: var(--s3); font-size: var(--fs-title); font-weight: 700; flex-wrap: wrap; justify-content: center; }
  .server { padding-left: var(--s3); border-left: 1px solid var(--border-strong); font-weight: 500; color: var(--text-2); }
  .card { width: min(580px, 100%); display: flex; flex-direction: column; gap: 18px; padding: var(--s6);
    border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); }
  .step { display: flex; gap: var(--s3); align-items: flex-start; }
  .n { flex-shrink: 0; display: inline-flex; align-items: center; justify-content: center; width: 26px; height: 26px;
    border-radius: 50%; background: var(--accent-muted); color: var(--accent); font-size: var(--fs-meta); font-weight: 700; }
  .note { display: flex; gap: var(--s3); padding: 14px; border-radius: var(--r-md); background: var(--raised); color: var(--text-2); }
  .note :global(svg) { flex-shrink: 0; color: var(--accent); }
  .hint { font-size: var(--fs-meta); color: var(--text-3); }
  .code { display: flex; gap: var(--s3); flex-wrap: wrap; }
  .code input { flex: 1 1 180px; min-width: 0; height: 56px; padding: 0 var(--s4); border-radius: var(--r-md); border: 1px solid var(--border);
    background: var(--field); color: var(--text); font-family: var(--mono); font-size: clamp(20px, 6vw, 28px); letter-spacing: 3px; text-align: center; }
  .code input:focus { outline: 2px solid transparent; border-color: var(--accent); box-shadow: inset 0 0 0 0.5px var(--accent); }
  .code .button { height: 56px; }
  a.button { align-self: flex-start; }
  @media (max-width: 520px) { .card { padding: 22px 18px; } }
  /* A phone: the code on its own line, all nine digits in sight, then Continue. */
  @media (max-width: 480px) { .code { flex-direction: column; } .code input, .code .button { flex: none; width: 100%; } }
</style>
