<!-- Helping someone who isn't on this server: a code to read out (they
     type it at this server's /help), or a link to send them; then their
     computer, once they've run it, ready to connect to. -->
<script>
  import { t } from '../lib/i18n.js';
  import { api } from '../lib/api.js';
  import Copy from '../lib/Copy.svelte';
  import Icon from '../lib/Icon.svelte';
  import Modal from '../lib/Modal.svelte';
  import { sessionTarget } from '../lib/pwa.js';
  import { until } from '../lib/time.js';

  let { onClose } = $props();

  let link = $state(null);
  let ready = $state(null);
  // They've opened the help page.
  let opened = $state(false);
  // Its hour is up (or it was taken back) before anyone used it.
  let ranOut = $state(false);
  // The page, as it's read out: no https://.
  const page = $derived(link?.code_page?.replace(/^https?:\/\//, '') ?? '');
  let error = $state('');
  let busy = $state(false);

  async function make() {
    busy = true;
    error = '';
    try {
      link = await api('POST', '/join-links', { help: true });
      opened = false;
      ranOut = false;
    } catch (e) {
      error = e.message;
    }
    busy = false;
  }

  // Cancel Code: taken back, so it can't be used, and the dialog closes.
  async function cancelCode(close) {
    busy = true;
    try {
      await api('DELETE', `/join-links/${link.token}`);
      close();
    } catch (e) {
      error = e.message;
    }
    busy = false;
  }

  // Watches for their computer coming up, while the link is out.
  $effect(() => {
    if (!link || ready || ranOut) return;
    const token = link.token;
    const every = setInterval(async () => {
      try {
        const s = await api('GET', `/join-links/${token}`);
        opened = s.opened;
        if (s.joined && s.online) ready = { name: s.joined, id: s.device };
        else if (s.usable === false && !s.joined) ranOut = true;
      } catch {}
    }, 2000);
    return () => clearInterval(every);
  });

  const canShare = typeof navigator !== 'undefined' && typeof navigator.share === 'function';
  async function share() {
    try {
      await navigator.share({ title: t('helpShareSubject'), text: t('helpShareText', { url: link.url }) });
    } catch {
      // Closed without sharing, or the browser said no: nothing to say.
    }
  }
</script>

<Modal title={ready ? t('helpReadyTitle', { name: ready.name }) : t('helpTitle')} {onClose}>
  {#snippet children()}
    {#if ready}
      <div class="done">
        <span class="tick"><Icon name="check-circle" size={28} /></span>
        <p>{t('helpReadyBody', { name: ready.name })}</p>
      </div>
    {:else if link && ranOut}
      <p class="muted" role="status">{t('helpCodeRanOut')}</p>
      {#if error}<p class="error" role="alert">{error}</p>{/if}
    {:else if link}
      {@const [before, after] = t('helpCodeAsk', { page: '\u0000' }).split('\u0000')}
      <p class="muted">{before}<strong class="page">{page}</strong>{after}</p>
      <div class="code" aria-label={link.code}>{link.code.slice(0, 3)}<span></span>{link.code.slice(3, 6)}<span></span>{link.code.slice(6)}</div>
      <p class="hint">{t('helpCodeHint')}{#if link.expires}{' '}{t('helpWorksUntil', { until: until(link.expires) })}{/if}</p>
      <!-- A phone's camera opens the link: nothing typed there. -->
      {#if link.qr}
        <div class="scan">
          <div class="qr">{@html link.qr}</div>
          <p class="hint">{t('helpQrHint')}</p>
        </div>
      {/if}
      <details>
        <summary>{t('helpOrLink')}</summary>
        <Copy label={t('helpLinkLabel')} value={link.url} />
        <Copy label={t('helpCommandLabel')} value={link.command} />
        <!-- Share, as the app's, where the browser can (most phones' and
             some computers'). -->
        {#if canShare}
          <div><button class="button small" type="button" onclick={share}><Icon name="export" size={16} />{t('helpShare')}</button></div>
        {/if}
      </details>
      <div class="waiting" role="status">
        <span class="pulse"></span>{opened ? t('helpWaitingRun') : t('helpWaitingOpen')}
      </div>
      {#if error}<p class="error" role="alert">{error}</p>{/if}
    {:else}
      <p class="muted">{t('helpIntro')}</p>
      {#if error}<p class="error" role="alert">{error}</p>{/if}
    {/if}
  {/snippet}
  {#snippet footer(close)}
    {#if ready}
      <button class="button text" type="button" onclick={close}>{t('helpLater')}</button>
      <a class="button primary" href="/connect/{ready.id}" target={sessionTarget()} rel="noopener" onclick={close}>{t('commonConnect')}</a>
    {:else if link && ranOut}
      <button class="button text" type="button" onclick={close}>{t('helpClose')}</button>
      <button class="button primary" type="button" disabled={busy} onclick={make}><Icon name="headset" size={18} />{t('helpNewCode')}</button>
    {:else if link}
      <button class="button text" type="button" disabled={busy} onclick={() => cancelCode(close)}>{t('helpCancelCode')}</button>
      <button class="button" type="button" onclick={close}>{t('helpClose')}</button>
    {:else}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button primary" type="button" disabled={busy} onclick={make}><Icon name="headset" size={18} />{t('helpGetCode')}</button>
    {/if}
  {/snippet}
</Modal>

<style>
  .hint { font-size: var(--fs-meta); color: var(--text-3); }
  .scan { display: flex; align-items: center; gap: var(--s3); }
  .qr { flex: none; width: 112px; height: 112px; padding: var(--s1); background: #fff; }
  .qr :global(svg) { display: block; width: 100%; height: 100%; }
  .page { color: var(--text); overflow-wrap: anywhere; }
  .code { display: flex; justify-content: center; align-items: center; gap: 0; padding: 18px; border-radius: var(--r-md);
    background: var(--surface); border: 1px solid var(--border); font-family: var(--mono); font-size: clamp(26px, 7vw, 38px); font-weight: 700;
    letter-spacing: 4px; color: var(--accent); }
  .code span { width: 14px; }
  details { display: flex; flex-direction: column; gap: var(--s3); }
  details[open] { padding-bottom: var(--s1); }
  summary { cursor: pointer; color: var(--text-2); font-weight: 500; font-size: var(--fs-body); margin-bottom: 10px; }
  .waiting { display: flex; align-items: center; gap: 10px; padding: var(--s3) 14px; border-radius: var(--r-md);
    background: var(--surface); color: var(--text-2); font-size: var(--fs-body); }
  .pulse { width: 8px; height: 8px; border-radius: 50%; background: var(--accent-fill); animation: pulse 1.4s ease-in-out infinite; }
  @keyframes pulse { 50% { opacity: 0.25; } }
  @media (prefers-reduced-motion: reduce) { .pulse { animation: none; } }
  .done { display: flex; flex-direction: column; align-items: center; gap: 10px; padding: var(--s2) 0; text-align: center; }
  .tick { display: inline-flex; padding: var(--s3); border-radius: 50%; background: var(--accent-muted); color: var(--accent); }
</style>
