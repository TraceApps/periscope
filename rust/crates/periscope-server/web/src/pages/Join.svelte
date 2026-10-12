<!-- An install link, opened on the computer being added: anyone with the
     link sees it, no sign-in. -->
<script>
  import { t } from '../lib/i18n.js';
  import InstallCommand from '../lib/InstallCommand.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import { api } from '../lib/api.js';
  import Copy from '../lib/Copy.svelte';
  import Icon from '../lib/Icon.svelte';
  import { until } from '../lib/time.js';
  import Logo from '../lib/Logo.svelte';
  import { server } from '../lib/server.svelte.js';

  let { token } = $props();
  let info = $state(null);
  let error = $state('');

  // Joined while this page is open: said here, so whoever's at this
  // computer knows they're done.
  let joinedNow = $state(false);
  $effect(() => {
    api('GET', `/join/${encodeURIComponent(token)}`)
      .then((i) => (info = i))
      .catch((e) => (error = e.status === 404 ? 'missing' : e.message));
  });
  $effect(() => {
    if (!info?.usable || info.many || joinedNow) return;
    const every = setInterval(async () => {
      try {
        const now = await api('GET', `/join/${encodeURIComponent(token)}`);
        if (now.used) joinedNow = true;
      } catch {}
    }, 3000);
    return () => clearInterval(every);
  });

  const base = location.origin;
  const url = $derived(`${base}/join/${token}`);
  const ua = navigator.userAgent;
  const windows = /Windows/.test(ua);
  const linux = /Linux|X11|CrOS/.test(ua) && !/Android/.test(ua);
  const arm = /aarch64|arm64/i.test(ua);
  const known = windows || linux;
  const expires = $derived(info?.expires ? until(info.expires) : '');
</script>

<main>
  <div class="brand">
    <Logo size={36} /><span>Periscope</span>
    {#if server.name}<span class="server">{server.name}</span>{/if}
  </div>
  <section class="card">
    <!-- Said aloud when it's in: the page changes under whoever's reading. -->
    <p class="visually-hidden" aria-live="polite">{joinedNow ? t('joinDoneTitle') : ''}</p>
    {#if error === 'missing'}
      <h1>{t('joinLinkBadTitle')}</h1>
      <p class="muted">{t('joinLinkBadBody')}</p>
    {:else if error}
      <p class="error" role="alert">{error}</p>
    {:else if !info}
      <Spinner />
    {:else if joinedNow}
      <span class="lit" aria-hidden="true"><Icon name="check-circle" size={30} /></span>
      <h1>{t('joinDoneTitle')}</h1>
      <p class="muted">{t('joinDoneBody', { inviter: info.inviter })}</p>
    {:else if info.used}
      <h1>{t('joinUsedTitle')}</h1>
      <p class="muted">{t('joinUsedBody', { inviter: info.inviter })}</p>
    {:else if !info.usable}
      <h1>{t('joinExpiredTitle')}</h1>
      <p class="muted">
        {info.many ? t('joinExpiredDeployKey', { inviter: info.inviter }) : t('joinExpiredLink', { inviter: info.inviter })}
      </p>
    {:else}
      <h1>{t('firstTitle')}</h1>
      <p class="muted">{t('joinInvitedBody', { inviter: info.inviter })}</p>

      {#if known}
        <div class="step">
          <span class="n">1</span>
          <p>{t('joinStepPaste')}</p>
        </div>
        <InstallCommand {url} platform={windows ? 'windows' : 'linux'} />
        <div class="step">
          <span class="n">2</span>
          {#if windows}
            <p>{t('joinStepWindows')}</p>
          {:else}
            <p>{t('joinStepLinux')}</p>
          {/if}
        </div>
      {:else}
        <div class="note">
          <Icon name="terminal" />
          <p>{t('joinUnsupported')}</p>
        </div>
        <Copy label={t('joinInstallLink')} value={url} />
      {/if}

      <details>
        <summary>{t('joinManual')}</summary>
        <div class="manual">
          {#if windows}
            <p class="muted">{t('joinDownloadAgent')}</p>
            <div class="downloads">
              <a class="button primary" href="/downloads/periscope-agent-windows-x64.exe" download>
                <Icon name="download-simple" size={18} />{t('joinDownloadWindows')}</a>
            </div>
            <p class="muted">{t('joinWindowsService')}</p>
            <pre>.\periscope-agent-windows-x64.exe install-service --join {url}</pre>
            <p class="muted">{t('joinWindowsUser')}</p>
            <pre>.\periscope-agent-windows-x64.exe join {url}
.\periscope-agent-windows-x64.exe install</pre>
          {:else}
            <p class="muted">{t('joinDownloadForCpu')}</p>
            <div class="downloads">
              <a class="button" class:primary={linux && !arm} href="/downloads/periscope-agent-linux-x86_64" download>
                <Icon name="download-simple" size={18} />{t('joinDownloadIntel')}</a>
              <a class="button" class:primary={linux && arm} href="/downloads/periscope-agent-linux-aarch64" download>
                <Icon name="download-simple" size={18} />{t('joinDownloadArm')}</a>
              <a class="button" href="/downloads/periscope-agent-windows-x64.exe" download>
                <Icon name="download-simple" size={18} />{t('joinDownloadWindows')}</a>
            </div>
            <p class="muted">{t('joinLinuxSteps')}</p>
            <pre>chmod +x periscope-agent-linux-*
./periscope-agent-linux-* join {url}
./periscope-agent-linux-* install</pre>
          {/if}
        </div>
      </details>

      <p class="hint">
        {#if info.many}
          {info.left != null
            ? info.expires
              ? t('joinManyLeftUntil', { count: info.left, expires })
              : t('joinManyLeft', { count: info.left })
            : info.expires
              ? t('joinManyUntil', { expires })
              : t('joinMany')}
        {:else}
          {t('joinWorksOnce', { expires })}
        {/if}
      </p>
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
  details { border-top: 1px solid var(--border); padding-top: 14px; }
  summary { cursor: pointer; font-weight: 600; font-size: var(--fs-body); color: var(--text-2); }
  .manual { display: flex; flex-direction: column; gap: var(--s3); margin-top: 14px; }
  .downloads { display: flex; gap: 10px; flex-wrap: wrap; }
  pre { margin: 0; padding: 14px; border-radius: var(--r-md); background: var(--canvas); border: 1px solid var(--border);
    font: 13px/1.6 var(--mono); white-space: pre-wrap; word-break: break-all; }
  .hint { font-size: var(--fs-meta); color: var(--text-3); }
  @media (max-width: 520px) { .card { padding: 22px 18px; } }
  .lit { width: 64px; height: 64px; border-radius: 50%; display: grid; place-items: center; margin-bottom: var(--s2);
    background: color-mix(in srgb, var(--online) 18%, transparent); color: var(--online); }
</style>
