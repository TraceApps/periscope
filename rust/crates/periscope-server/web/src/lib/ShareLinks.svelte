<!-- A computer's share links: a time-limited link to watch it with no
     account (watch only; the computer asks first unless that's turned off).
     As the app's: a row that opens Make a Link (made and copied in one go),
     then the links that still work, each with Turn Off. -->
<script>
  import Select from './Select.svelte';
  import Modal from './Modal.svelte';
  import { api } from './api.js';
  import { until } from './time.js';
  import Copy from './Copy.svelte';
  import Icon from './Icon.svelte';
  import { toast } from './toast.svelte.js';
  import { t } from './i18n.js';

  let { id, name } = $props();
  let links = $state([]);
  let error = $state('');
  // The dialog's choices, while it's open.
  let making = $state(null);
  let busy = $state(false);
  // A link the browser couldn't copy (plain http): shown to copy by hand.
  let made = $state(null);

  async function load() {
    try {
      links = (await api('GET', `/devices/${id}/share-links`)).links;
      error = '';
    } catch (e) {
      error = e.message;
    }
  }
  $effect(() => { load(); });

  async function make(close) {
    busy = true;
    try {
      const r = await api('POST', `/devices/${id}/share-links`, {
        minutes: Number(making.minutes),
        uses: making.uses === '' || making.uses == null ? null : Math.min(1000, Math.max(1, Number(making.uses))),
        ask: making.ask,
      });
      close(true);
      try {
        await navigator.clipboard.writeText(r.url);
        made = null;
        toast(t('shareLinkCopied'));
      } catch {
        made = r;
      }
      await load();
    } catch (e) {
      toast(e.message, { error: true });
    }
    busy = false;
  }

  async function revoke(token) {
    try {
      await api('DELETE', `/share-links/${token}`);
      if (made?.token === token) made = null;
      toast(t('shareLinkTurnedOff'));
      await load();
    } catch (e) {
      toast(e.message, { error: true });
    }
  }
  const cap = (s) => (s ? s.charAt(0).toUpperCase() + s.slice(1) : s);
</script>

<section class="card" aria-labelledby="share-links">
  <h2 id="share-links">{t('shareLinkTitle')}</h2>
  <div class="rows">
    <button class="row go" type="button" onclick={() => (making = { minutes: 60, uses: '', ask: true })}>
      <span class="tile"><Icon name="link" size={18} /></span>
      <span class="text"><b>{t('shareLinkMake')}</b><span class="muted small">{t('shareLinkMakeBody')}</span></span>
      <Icon name="caret-right" size={16} />
    </button>
    {#if error}
      <div class="row">
        <span class="tile"><Icon name="cloud-slash" size={18} /></span>
        <span class="text">{t('manageLoadFailed', { error })}</span>
        <button class="button small text" type="button" onclick={load}>{t('manageTryAgain')}</button>
      </div>
    {/if}
    {#if made}
      <div class="row"><Copy label={t('shareLinkNew')} value={made.url} /></div>
    {/if}
    {#each links as l (l.token)}
      <div class="row">
        <span class="tile"><Icon name="clock-countdown" size={18} /></span>
        <span class="text"><b>{cap(until(l.expires))}</b>
          <span class="muted small">{[l.in_use ? t('shareLinkInUse') : '', l.uses_left === 0 ? t('shareLinkNoUsesLeft') : l.uses_left != null ? t('shareLinkUsesLeft', { n: l.uses_left }) : '', l.ask ? '' : t('shareLinkNoAsk'), t('shareLinkMadeBy', { name: l.by })].filter(Boolean).join(', ')}</span></span>
        <!-- A change of state: an outlined button, as the app's. -->
        <button class="button small" type="button" onclick={() => revoke(l.token)}>{t('shareLinkOff')}</button>
      </div>
    {/each}
  </div>
  <p class="muted small">{t('shareLinkBody', { name })}</p>
</section>

{#if making}
  <Modal title={t('shareLinkMake')} onClose={() => (making = null)}>
    {#snippet children()}
      <p class="muted">{t('shareLinkDialogBody')}</p>
      <div class="field">
        <label for="share-for">{t('shareLinkWorksFor')}</label>
        <Select id="share-for" value={making.minutes} onchange={(v) => (making.minutes = v)}
          options={[{ value: 15, label: t('shareFor15') }, { value: 60, label: t('shareFor1h') }, { value: 480, label: t('shareFor8h') }, { value: 1440, label: t('shareFor1d') }, { value: 10080, label: t('shareFor7d') }]} />
      </div>
      <div class="field">
        <label for="share-uses">{t('shareLinkOpens')}</label>
        <input id="share-uses" type="number" min="1" max="1000" placeholder={t('shareLinkAnyNumber')} bind:value={making.uses}>
      </div>
      <label class="switch">
        <input type="checkbox" role="switch" class="toggle" bind:checked={making.ask}>
        <span><b>{t('shareLinkAsk')}</b><span class="muted small">{t('shareLinkAskBody')}</span></span>
      </label>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button primary" type="button" disabled={busy} onclick={() => make(close)}><Icon name="link" size={18} />{t('shareLinkMakeCopy')}</button>
    {/snippet}
  </Modal>
{/if}

<style>
  /* A section of the computer's page, as its others are. */
  .card { display: flex; flex-direction: column; gap: var(--s3); margin-top: 28px; }
  h2 { margin: 0; font-size: var(--fs-name); font-weight: 700; }
  .rows { border-top: 1px solid var(--border); }
  .row { display: flex; align-items: center; gap: var(--s3); width: 100%; padding: var(--s3) 0; border: 0; border-bottom: 1px solid var(--border);
    background: none; color: var(--text); font: inherit; text-align: left; }
  .row.go { cursor: pointer; }
  .row.go:hover b { color: var(--accent); }
  .row.go > :global(svg) { color: var(--text-3); flex: none; }
  .row > :global(.copy), .row > :global(div) { flex: 1; }
  .tile { flex: none; display: grid; place-items: center; width: 32px; height: 32px; border-radius: var(--r-sm); background: var(--high); color: var(--text-2); }
  .text { flex: 1; display: flex; flex-direction: column; gap: 2px; min-width: 0; }
  .text b { font-weight: 600; }
  .small { font-size: var(--fs-meta); }
  p.small { margin: 0; }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: var(--fs-meta); font-weight: 600; }
  /* The switch on the right, as everywhere (the app's too). */
  .switch { display: flex; flex-direction: row-reverse; justify-content: space-between; gap: var(--s3); align-items: flex-start; cursor: pointer; }
  .switch .toggle { margin-top: 3px; flex: none; }
  .switch > span { display: flex; flex-direction: column; gap: 2px; font-size: var(--fs-body); }
  .button.small { height: 34px; padding: 0 14px; font-size: var(--fs-body); white-space: nowrap; flex: none; }
</style>
