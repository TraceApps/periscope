<!-- A computer's share links: a time-limited link to watch it with no
     account (watch only; the computer asks first unless that's turned off). -->
<script>
  import Select from './Select.svelte';
  import { api } from './api.js';
  import { until } from './time.js';
  import Copy from './Copy.svelte';
  import Icon from './Icon.svelte';
  import { toast } from './toast.svelte.js';
  import { t } from './i18n.js';

  let { id, name } = $props();
  let links = $state([]);
  let minutes = $state(60);
  let uses = $state('');
  let ask = $state(true);
  let made = $state(null);
  let error = $state('');
  let busy = $state(false);

  async function load() {
    try {
      links = (await api('GET', `/devices/${id}/share-links`)).links;
    } catch (e) {
      error = e.message;
    }
  }
  $effect(() => { load(); });

  async function make(e) {
    e.preventDefault();
    busy = true;
    error = '';
    try {
      made = await api('POST', `/devices/${id}/share-links`, {
        minutes: Number(minutes),
        uses: uses === '' ? null : Number(uses),
        ask,
      });
      await load();
    } catch (err) {
      error = err.message;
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
      error = e.message;
    }
  }
</script>

<section class="card" aria-labelledby="share-links">
  <h2 id="share-links">{t('shareLinkTitle')}</h2>
  <p class="muted small">{t('shareLinkBody', { name })}</p>
  <form onsubmit={make}>
    <div class="grid">
      <div class="field">
        <label for="share-for">{t('shareLinkWorksFor')}</label>
        <Select id="share-for" value={minutes} onchange={(v) => (minutes = v)}
          options={[{ value: 15, label: t('shareFor15') }, { value: 60, label: t('shareFor1h') }, { value: 480, label: t('shareFor8h') }, { value: 1440, label: t('shareFor1d') }, { value: 10080, label: t('shareFor7d') }]} />
      </div>
      <div class="field">
        <label for="share-uses">{t('shareLinkOpens')}</label>
        <input id="share-uses" type="number" min="1" max="1000" placeholder={t('shareLinkAnyNumber')} bind:value={uses}>
      </div>
    </div>
    <label class="switch">
      <input type="checkbox" role="switch" class="toggle" bind:checked={ask}>
      <span><b>{t('shareLinkAsk')}</b><span class="muted small">{t('shareLinkAskBody')}</span></span>
    </label>
    <div><button class="button primary small" disabled={busy}><Icon name="link" size={16} />{t('shareLinkMake')}</button></div>
  </form>
  {#if made}
    <Copy label={t('shareLinkNew')} value={made.url} />
  {/if}
  {#if links.length}
    <ul class="list">
      {#each links as l (l.token)}
        <li>
          <span class="link"><span class="mono">…{l.token.slice(-6)}</span> <span class="muted small">{[until(l.expires), l.in_use ? t('shareLinkInUse') : '', l.uses_left === 0 ? t('shareLinkNoUsesLeft') : l.uses_left != null ? t('shareLinkUsesLeft', { n: l.uses_left }) : '', l.ask ? '' : t('shareLinkNoAsk'), t('shareLinkMadeBy', { name: l.by })].filter(Boolean).join(', ')}</span></span>
          <button class="button small" type="button" onclick={() => revoke(l.token)}><Icon name="toggle-left" size={16} />{t('shareLinkOff')}</button>
        </li>
      {/each}
    </ul>
  {/if}
  {#if error}<p class="error" role="alert">{error}</p>{/if}
</section>

<style>
  /* A section of the computer's page, as its others are. */
  .card { display: flex; flex-direction: column; gap: 14px; max-width: 980px; margin-top: 28px; }
  h2 { margin: 0; font-size: var(--fs-name); font-weight: 700; }
  .link { display: flex; flex-wrap: wrap; gap: var(--s1) var(--s2); align-items: baseline; min-width: 0; }
  form { display: flex; flex-direction: column; gap: 14px; }
  .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(160px, 1fr)); gap: var(--s3); }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: var(--fs-meta); font-weight: 600; }
  /* The switch on the right, as everywhere (the app's too). */
  .switch { display: flex; flex-direction: row-reverse; justify-content: space-between; gap: var(--s3); align-items: flex-start; cursor: pointer; }
  .switch .toggle { margin-top: 3px; flex: none; }
  .switch > span { display: flex; flex-direction: column; gap: 2px; font-size: var(--fs-body); }
  .list { margin: 0; padding: 0; list-style: none; border: 1px solid var(--border); border-radius: var(--r-md); }
  .list li { display: flex; align-items: center; justify-content: space-between; gap: var(--s3); padding: 10px 14px; border-bottom: 1px solid var(--border); }
  .list li:last-child { border-bottom: 0; }
  .mono { font-family: var(--mono); font-size: var(--fs-meta); }
  .small { font-size: var(--fs-meta); }
  .button.small { height: 34px; padding: 0 14px; font-size: var(--fs-body); white-space: nowrap; flex: none; }
</style>
