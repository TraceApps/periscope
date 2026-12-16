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
  import { openReports } from '../lib/help-report.js';

  // onInvite: I Have a Helper Invite, after this closes.
  let { onClose, onInvite = null } = $props();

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
  {#snippet children(close)}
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
        <summary>{t('helpOrLink')}<span class="chev"><Icon name="caret-down" size={18} /></span></summary>
        <Copy label={t('helpLinkLabel')} value={link.url} />
        <Copy label={t('helpCommandLabel')} value={link.command} />
        <!-- Share, as the app's, where the browser can (most phones' and
             some computers'). -->
        {#if canShare}
          <div><button class="button small" type="button" onclick={share}><Icon name="export" size={16} />{t('helpShare')}</button></div>
        {/if}
      </details>
      <div class="waiting" role="status">
        <span class="spinner small" aria-hidden="true"></span>{opened ? t('helpWaitingRun') : t('helpWaitingOpen')}
      </div>
      {#if error}<p class="error" role="alert">{error}</p>{/if}
    {:else}
      <p class="muted">{t('helpIntro')}</p>
      {#if error}<p class="error" role="alert">{error}</p>{/if}
      <!-- The other way round: a helper in someone's help session sent
           this person a link to join it. -->
      {#if onInvite}
        <p class="other"><span class="hint">{t('helperInviteHaveBody')}</span>
          <button class="button text" type="button" disabled={busy} onclick={() => { close(); onInvite(); }}>{t('helperInviteHave')}</button></p>
      {/if}
      <!-- What happened in earlier ones: their Session Reports. -->
      <p class="other"><span class="hint">{t('reportsHelpBody')}</span>
        <button class="button text" type="button" onclick={() => { close(); openReports(null, '/devices'); }}>{t('reportsTitle')}</button></p>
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
  .other { display: flex; flex-wrap: wrap; align-items: center; gap: 0 var(--s1); margin: 0; }
  .scan { display: flex; align-items: center; gap: var(--s3); }
  .qr { flex: none; width: 112px; height: 112px; padding: var(--s1); background: #fff; }
  .qr :global(svg) { display: block; width: 100%; height: 100%; }
  .page { color: var(--text); overflow-wrap: anywhere; }
  /* Grey, as the app's: a value to read out, not a box to type in. */
  .code { display: flex; justify-content: center; align-items: center; gap: 0; padding: 18px; border-radius: var(--r-md);
    background: var(--canvas); border: 1px solid var(--border); font-family: var(--mono); font-size: clamp(26px, 7vw, 38px); font-weight: 700;
    letter-spacing: 4px; color: var(--accent); }
  .code span { width: 14px; }
  details { display: flex; flex-direction: column; gap: var(--s3); }
  /* Opening, its content grows over the quick token on its ease; closing,
     it folds away on exit, as the app's ExpansionTile. (Browsers without
     ::details-content open it at once.) */
  details { interpolate-size: allow-keywords; }
  details::details-content { block-size: 0; overflow: clip; transition: block-size var(--quick) var(--exit), content-visibility var(--quick) allow-discrete; }
  details[open]::details-content { block-size: auto; transition-timing-function: var(--ease); }
  @media (prefers-reduced-motion: reduce) { details::details-content { transition: none; } }
  details[open] { padding-bottom: var(--s1); }
  /* Bold, with its chevron at the end, as the app's. */
  summary { display: flex; align-items: center; justify-content: space-between; gap: var(--s3); min-height: var(--min-tap); list-style: none;
    cursor: pointer; color: var(--text); font-weight: 600; font-size: var(--fs-body); }
  summary::-webkit-details-marker { display: none; }
  summary::before { content: none; }
  summary:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; border-radius: var(--r-sm); }
  .chev { display: inline-flex; color: var(--text-2); transition: transform var(--quick) var(--ease); }
  details[open] .chev { transform: rotate(180deg); }
  details[open] summary { margin-bottom: 10px; }
  /* A grey pill with a spinner, as the app's. */
  .waiting { display: flex; align-items: center; gap: var(--s3); padding: var(--s3) 14px; border-radius: var(--r-md);
    background: var(--canvas); color: var(--text-2); font-size: var(--fs-body); }
  .waiting .spinner { flex: none; }
  .done { display: flex; flex-direction: column; align-items: center; gap: 10px; padding: var(--s2) 0; text-align: center; }
  .tick { display: inline-flex; padding: var(--s3); border-radius: 50%; background: var(--accent-muted); color: var(--accent); }
</style>
