<!-- A new server's first page, as the first minute should be: add the
     computer this page is open on. The install link is made at once (Home,
     connecting right away; both can be changed on its page), the command
     for this computer's system is ready to copy, and the page waits for it
     to check in, then says so with Connect. Another computer, many at once,
     or a machine without the agent are the quieter ways. -->
<script>
  import { untrack } from 'svelte';
  import { api } from './api.js';
  import { t } from './i18n.js';
  import Icon from './Icon.svelte';
  import Logo from './Logo.svelte';
  import InstallCommand from './InstallCommand.svelte';
  import LoadError from './LoadError.svelte';

  // owner: who's signed in (the kept link is theirs alone). onConnect(id):
  // its session. onAnother, onMany, onHost: the other ways (onHost null
  // while the server can't reach machines without the agent).
  let { owner, onConnect, onAnother, onMany, onHost = null, onDone } = $props();

  let link = $state(null);
  let error = $state('');
  // { name, device } once it has checked in.
  let joined = $state(null);

  // One link for this visit, kept so a reload doesn't make another; kept
  // only while the server still has it unused (not after its computer was
  // removed, nor on a server set up again at the same address).
  const key = () => `periscope-first-link-${owner}`;
  async function start() {
    error = '';
    link = null;
    let kept = null;
    try { kept = JSON.parse(sessionStorage.getItem(key()) ?? 'null'); } catch {}
    if (kept?.token && kept.expires > Date.now() / 1000 + 600) {
      try {
        const s = await api('GET', `/join-links/${kept.token}`);
        if (s.device == null && s.usable !== false) { link = kept; return; }
      } catch {}
    }
    try {
      const made = await api('POST', '/join-links', { group: 'Home', access: 'unattended' });
      link = made;
      try { sessionStorage.setItem(key(), JSON.stringify(made)); } catch {}
    } catch (e) {
      error = e.message;
    }
  }
  $effect(() => { untrack(start); });

  /** Whether its computer has checked in, asked now: the page's own list
   *  can see it before this page's next look. */
  export async function check() {
    if (joined) return true;
    const token = link?.token;
    if (!token) return false;
    try {
      const s = await api('GET', `/join-links/${token}`);
      if (s.joined && s.device) {
        joined = { name: s.joined, device: s.device };
        try { sessionStorage.removeItem(key()); } catch {}
        return true;
      }
    } catch (e) {
      // Gone from the server: a new one.
      if (e.status === 404 && link?.token === token) start();
    }
    return false;
  }

  $effect(() => {
    if (!link || joined) return;
    const expires = link.expires;
    const every = setInterval(() => {
      // Not while nobody can see it (a hidden tab); again once back.
      if (document.hidden) return;
      if (Date.now() / 1000 > expires) { start(); return; }
      check();
    }, 2000);
    return () => clearInterval(every);
  });
</script>

<section class="first" aria-labelledby="first-title">
  <!-- Said aloud when it checks in: the waiting line goes with it. -->
  <p class="visually-hidden" aria-live="polite">{joined ? t('firstJoined', { name: joined.name }) : ''}</p>
  {#if joined}
    <span class="lit" aria-hidden="true"><Icon name="check-circle" size={30} /></span>
    <h2 id="first-title">{t('firstJoined', { name: joined.name })}</h2>
    <p class="muted">{t('firstJoinedBody')}</p>
    <div class="actions">
      <button class="button text" type="button" onclick={onDone}>{t('manageDone')}</button>
      <button class="button primary" type="button" onclick={() => onConnect(joined.device)}><Icon name="plugs-connected" size={18} />{t('commonConnect')}</button>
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
        <LoadError {error} onRetry={start} />
      {:else}
        <span class="spinner" role="status" aria-label={t('addComputerMaking')}></span>
      {/if}
    </div>
    <div class="other">
      <button class="button text" type="button" onclick={onAnother}><Icon name="monitor-arrow-up" size={18} />{t('firstAnother')}</button>
      <button class="button text" type="button" onclick={onMany}><Icon name="rocket-launch" size={18} />{t('firstMany')}</button>
      {#if onHost}<button class="button text" type="button" onclick={onHost}><Icon name="plus" size={18} />{t('firstHost')}</button>{/if}
    </div>
  {/if}
</section>

<style>
  .first { display: flex; flex-direction: column; align-items: center; gap: 10px; max-width: 620px; margin: 0 auto; padding: var(--s6) 0; text-align: center; }
  h2 { margin: 6px 0 0; font-size: var(--fs-page); text-wrap: balance; }
  .first > p { margin: 0 0 var(--s2); max-width: 520px; }
  .steps { display: flex; flex-direction: column; gap: var(--s3); width: 100%; text-align: left; }
  .waiting { display: flex; align-items: center; gap: 10px; padding: var(--s3) 14px; border-radius: var(--r-md); background: var(--surface); border: 1px solid var(--border); color: var(--text-2); font-size: var(--fs-body); }
  .pulse { width: 8px; height: 8px; border-radius: 50%; background: var(--accent-fill); animation: pulse 1.4s ease-in-out infinite; flex: none; }
  @keyframes pulse { 50% { opacity: 0.25; } }
  .other { display: flex; flex-wrap: wrap; justify-content: center; gap: var(--s1) var(--s3); margin-top: var(--s3); }
  .lit { width: 64px; height: 64px; border-radius: 50%; display: grid; place-items: center; background: color-mix(in srgb, var(--online) 18%, transparent); color: var(--online);
    animation: ping 1.2s ease-out 1; }
  @keyframes ping { from { box-shadow: 0 0 0 0 color-mix(in srgb, var(--online) 50%, transparent); } to { box-shadow: 0 0 0 24px transparent; } }
  .actions { display: flex; gap: var(--s2); margin-top: var(--s2); }
  @media (prefers-reduced-motion: reduce) { .pulse, .lit { animation: none; } }
</style>
