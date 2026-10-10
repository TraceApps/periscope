<!-- A new server's first page, as the first minute should be: add the
     computer this page is open on. The install link is made at once (Home,
     connecting right away; both can be changed on its page), the command
     for this computer's system is ready to copy, and the page waits for it
     to check in, then says so with Connect. Another computer, many at once,
     or a machine without the agent are the quieter ways. -->
<script>
  import { api } from './api.js';
  import { t } from './i18n.js';
  import Icon from './Icon.svelte';
  import Logo from './Logo.svelte';
  import InstallCommand from './InstallCommand.svelte';

  // onConnect(id): its session. onAnother, onMany, onHost: the other ways
  // (onHost null while the server can't reach machines without the agent).
  let { onConnect, onAnother, onMany, onHost = null, onDone } = $props();

  let link = $state(null);
  let error = $state('');
  // { name, device } once it has checked in.
  let joined = $state(null);

  // One link for this visit, kept so a reload doesn't make another.
  const KEY = 'periscope-first-link';
  $effect(() => {
    let kept = null;
    try { kept = JSON.parse(sessionStorage.getItem(KEY) ?? 'null'); } catch {}
    if (kept?.expires > Date.now() / 1000 + 600) { link = kept; return; }
    api('POST', '/join-links', { group: 'Home', access: 'unattended' })
      .then((made) => { link = made; try { sessionStorage.setItem(KEY, JSON.stringify(made)); } catch {} })
      .catch((e) => (error = e.message));
  });

  $effect(() => {
    if (!link || joined) return;
    const token = link.token;
    const every = setInterval(async () => {
      try {
        const s = await api('GET', `/join-links/${token}`);
        if (s.joined && s.device) {
          joined = { name: s.joined, device: s.device };
          try { sessionStorage.removeItem(KEY); } catch {}
        }
      } catch {}
    }, 2000);
    return () => clearInterval(every);
  });
</script>

<section class="first" aria-labelledby="first-title">
  {#if joined}
    <span class="lit" aria-hidden="true"><Icon name="check" size={30} /></span>
    <h2 id="first-title">{t('firstJoined', { name: joined.name })}</h2>
    <p class="muted">{t('firstJoinedBody')}</p>
    <div class="actions">
      <button class="button text" type="button" onclick={onDone}>{t('manageDone')}</button>
      <button class="button primary" type="button" onclick={() => onConnect(joined.device)}><Icon name="desktop" size={18} />{t('commonConnect')}</button>
    </div>
  {:else}
    <Logo size={56} />
    <h2 id="first-title">{t('firstTitle')}</h2>
    <p class="muted">{t('firstBody')}</p>
    <div class="steps">
      {#if link}
        <InstallCommand url={link.url} />
        <div class="waiting" role="status"><span class="pulse" aria-hidden="true"></span>{t('firstWaiting')}</div>
      {:else if error}
        <p class="error" role="alert">{error}</p>
      {:else}
        <span class="spinner" aria-hidden="true"></span>
      {/if}
    </div>
    <div class="other">
      <button class="button text" type="button" onclick={onAnother}><Icon name="link" size={18} />{t('firstAnother')}</button>
      <button class="button text" type="button" onclick={onMany}><Icon name="deploy" size={18} />{t('firstMany')}</button>
      {#if onHost}<button class="button text" type="button" onclick={onHost}><Icon name="desktop" size={18} />{t('firstHost')}</button>{/if}
    </div>
  {/if}
</section>

<style>
  .first { display: flex; flex-direction: column; align-items: center; gap: 10px; max-width: 620px; margin: 0 auto; padding: 32px 0; text-align: center; }
  h2 { margin: 6px 0 0; font-size: 24px; text-wrap: balance; }
  .first > p { margin: 0 0 8px; max-width: 520px; }
  .steps { display: flex; flex-direction: column; gap: 12px; width: 100%; text-align: left; }
  .waiting { display: flex; align-items: center; gap: 10px; padding: 12px 14px; border-radius: var(--r-md); background: var(--surface); border: 1px solid var(--border); color: var(--text-2); font-size: 14px; }
  .pulse { width: 8px; height: 8px; border-radius: 50%; background: var(--accent-fill); animation: pulse 1.4s ease-in-out infinite; flex: none; }
  @keyframes pulse { 50% { opacity: 0.25; } }
  .other { display: flex; flex-wrap: wrap; justify-content: center; gap: 4px 12px; margin-top: 12px; }
  .lit { width: 64px; height: 64px; border-radius: 50%; display: grid; place-items: center; background: color-mix(in srgb, var(--online) 18%, transparent); color: var(--online);
    animation: ping 1.2s ease-out 1; }
  @keyframes ping { from { box-shadow: 0 0 0 0 color-mix(in srgb, var(--online) 50%, transparent); } to { box-shadow: 0 0 0 24px transparent; } }
  .actions { display: flex; gap: 8px; margin-top: 8px; }
  @media (prefers-reduced-motion: reduce) { .pulse, .lit { animation: none; } }
</style>
