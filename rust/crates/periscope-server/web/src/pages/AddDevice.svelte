<!-- Adding a computer: pick where it goes and how it's reached, get a
     one-time install link, and watch for the computer to join. -->
<script>
  import { untrack } from 'svelte';
  import { t } from '../lib/i18n.js';
  import { api } from '../lib/api.js';
  import Copy from '../lib/Copy.svelte';
  import InstallCommand from '../lib/InstallCommand.svelte';
  import Icon from '../lib/Icon.svelte';
  import Segmented from '../lib/Segmented.svelte';
  import { until } from '../lib/time.js';

  // start: 'this' or 'other'. onConnect(id): its session, once it's in.
  let { user, onClose, start = 'this', onConnect = null } = $props();

  // Many computers are a deploy key's job, on the Deploy page (admins).
  function toDeploy() {
    dialog.close();
    history.pushState(null, '', '/deploy');
    dispatchEvent(new PopStateEvent('popstate'));
  }

  // Where it opens; after that, the person's choice.
  let where = $state(untrack(() => start));
  let joinedId = $state(null);
  let group = $state('Home');
  let access = $state('unattended');
  let link = $state(null);
  let joined = $state(null);
  let expired = $state(false);
  let busy = $state(false);
  let error = $state('');
  let dialog;

  $effect(() => {
    dialog.showModal();
  });

  async function make(e) {
    e.preventDefault();
    busy = true;
    error = '';
    try {
      link = await api('POST', '/join-links', { group, access });
    } catch (err) {
      error = err.message;
    }
    busy = false;
  }

  // Watches for the computer joining, while the link is up.
  $effect(() => {
    if (!link || joined || expired) return;
    const token = link.token;
    const every = setInterval(async () => {
      try {
        const status = await api('GET', `/join-links/${token}`);
        // A reply about a link since replaced says nothing about this one.
        if (link?.token !== token) return;
        if (status.joined) { joined = status.joined; joinedId = status.device; }
        else if (status.usable === false) { expired = true; }
      } catch {}
    }, 2000);
    return () => clearInterval(every);
  });

  // Start over with a fresh link once the old one has run out.
  function makeAnother() {
    link = null;
    joined = null;
    joinedId = null;
    expired = false;
    error = '';
  }

  const expires = $derived(link ? until(link.expires) : '');
</script>

<dialog bind:this={dialog} onclose={onClose} aria-labelledby="add-title">
  <header>
    <h2 id="add-title">{joined ? t('addComputerAdded') : t('computersAdd')}</h2>
    <button class="close" type="button" aria-label={t('commonClose')} onclick={() => dialog.close()}><Icon name="x" /></button>
  </header>

  {#if joined}
    <div class="done">
      <span class="tick"><Icon name="check-circle" size={28} /></span>
      <p>{t('addComputerJoined', { name: joined })}</p>
      <p class="muted">{t('firstJoinedBody')}</p>
    </div>
    <footer>
      <button class="button text" type="button" onclick={() => dialog.close()}>{t('manageDone')}</button>
      {#if onConnect && joinedId}<button class="button primary" type="button" onclick={() => { dialog.close(); onConnect(joinedId); }}>{t('commonConnect')}</button>{/if}
    </footer>
  {:else if link}
    <div class="body">
      {#if where === 'this'}
        <p class="muted">{t('addComputerRunHere')}</p>
        <InstallCommand url={link.url} />
        <Copy label={t('addComputerOrOpenLink')} value={link.url} />
      {:else}
        <p class="muted">{t('addComputerSendLink')}</p>
        <Copy label={t('addComputerLink')} value={link.url} />
        <InstallCommand url={link.url} label={t('addComputerOrRunThere')} />
      {/if}
      <p class="hint">{t('addComputerWorksOnce', { until: expires })}</p>
      <div class="waiting" class:spent={expired} role="status">
        {#if expired}
          <Icon name="clock-countdown" size={18} />{t('addComputerExpired')}
        {:else}
          <span class="pulse"></span>{t('addComputerWaiting')}
        {/if}
      </div>
    </div>
    <footer>
      <button class="button" type="button" onclick={() => dialog.close()}>{t('commonClose')}</button>
      {#if expired}<button class="button primary" type="button" onclick={makeAnother}>{t('addComputerMakeNew')}</button>{/if}
    </footer>
  {:else}
    <form class="body" onsubmit={make}>
      <Segmented fill label={t('addComputerWhich')} value={where} onchange={(v) => (where = v)} options={[
        { value: 'this', label: t('addComputerThis') },
        { value: 'other', label: t('firstAnother') },
        user?.role === 'admin'
          ? { value: 'many', label: t('firstMany') }
          : { value: 'many', label: t('firstMany'), note: t('addComputerAdminsOnly'), disabled: true },
      ]} />

      {#if where === 'many'}
        <p class="muted">{t('addComputerManyBody')}</p>
      {:else}
      <div class="field">
        <label for="group">{t('addComputerGroup')}</label>
        <input id="group" bind:value={group} maxlength="60" autocomplete="off">
        <span class="hint">{t('addComputerGroupHint')}</span>
      </div>

      <fieldset>
        <legend>{t('addComputerWhenConnects')}</legend>
        <label class="choice" class:on={access === 'unattended'}>
          <input type="radio" bind:group={access} value="unattended">
          <span><strong>{t('deviceAccessNow')}</strong><span class="muted">{t('deviceAccessNowBody')}</span></span>
        </label>
        <label class="choice" class:on={access === 'ask'}>
          <input type="radio" bind:group={access} value="ask">
          <span><strong>{t('deviceAccessAsk')}</strong><span class="muted">{t('deviceAccessAskBody')}</span></span>
        </label>
      </fieldset>

      {/if}
      {#if error}<p class="error" role="alert">{error}</p>{/if}
      <footer>
        <button class="button text" type="button" onclick={() => dialog.close()}>{t('commonCancel')}</button>
        {#if where === 'many'}
          <button class="button primary" type="button" onclick={toDeploy}>{t('addComputerOpenDeploy')}</button>
        {:else}
          <button class="button primary" type="submit" disabled={busy}><Icon name="monitor-arrow-up" size={18} />{t('addComputerMake')}</button>
        {/if}
      </footer>
    </form>
  {/if}
</dialog>

<style>
  dialog { width: min(560px, calc(100vw / var(--zoom, 1) - 32px)); padding: 0; border: 1px solid var(--border-strong); border-radius: var(--r-md);
    background: var(--raised); color: var(--text); }
  dialog::backdrop { background: rgb(3 5 8 / 0.7); }
  header { display: flex; align-items: center; justify-content: space-between; padding: 20px var(--s5) 0; }
  .close { display: inline-flex; padding: var(--s2); margin-right: -8px; border: 0; border-radius: var(--r-sm); background: transparent;
    color: var(--text-2); cursor: pointer; }
  .close:hover { background: var(--high); color: var(--text); }
  .body { display: flex; flex-direction: column; gap: 20px; padding: 20px var(--s5) 0; }
  footer { display: flex; justify-content: flex-end; gap: 10px; padding: var(--s5); }
  form footer { padding: var(--s1) 0 var(--s5); }
  .choice input { position: absolute; opacity: 0; pointer-events: none; }
  fieldset { display: flex; flex-direction: column; gap: var(--s2); margin: 0; padding: 0; border: 0; }
  legend { margin-bottom: var(--s2); font-size: var(--fs-meta); font-weight: 600; }
  .choice { position: relative; display: flex; padding: var(--s3) 14px; border-radius: var(--r-md); border: 1px solid var(--border-strong);
    background: var(--surface); cursor: pointer; }
  .choice > span { display: flex; flex-direction: column; gap: 2px; font-size: var(--fs-body); }
  .choice.on { border-color: var(--accent); background: var(--accent-muted); }
  .choice:has(input:focus-visible) { outline: 2px solid var(--accent); outline-offset: 2px; }
  .hint { font-size: var(--fs-meta); color: var(--text-3); }
  .waiting { display: flex; align-items: center; gap: 10px; padding: var(--s3) 14px; border-radius: var(--r-md);
    background: var(--surface); color: var(--text-2); font-size: var(--fs-body); }
  .waiting.spent { color: var(--danger); }
  .pulse { width: 8px; height: 8px; border-radius: 50%; background: var(--accent-fill); animation: pulse 1.4s ease-in-out infinite; }
  @keyframes pulse { 50% { opacity: 0.25; } }
  @media (prefers-reduced-motion: reduce) { .pulse { animation: none; } }
  .done { display: flex; flex-direction: column; align-items: center; gap: 10px; padding: 28px var(--s5) 0; text-align: center; }
  .tick { display: inline-flex; padding: var(--s3); border-radius: 50%; background: var(--accent-muted); color: var(--accent); }
</style>
