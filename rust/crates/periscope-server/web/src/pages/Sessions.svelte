<!-- What's open now, as the app's Sessions has it: Yours (the computers open
     in this browser's other tabs, which say so over a channel, and can be
     ended from here), then Everyone for an admin, or who is on your own
     computers for anyone else. Ending someone's session lets the viewer go
     (they can connect again; this isn't a ban). -->
<script>
  import Empty from '../lib/Empty.svelte';
  import PageHead from '../lib/PageHead.svelte';
  import { t } from '../lib/i18n.js';
  import { api } from '../lib/api.js';
  import Modal from '../lib/Modal.svelte';
  import OsBadge from '../lib/OsBadge.svelte';
  import Icon from '../lib/Icon.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import { toast } from '../lib/toast.svelte.js';
  import DisconnectConfirm from '../lib/DisconnectConfirm.svelte';
  import { confirmDisconnect } from '../lib/session-prefs.js';

  let { user, onShowComputers = () => {} } = $props();
  const admin = $derived(user.role === 'admin');

  let sessions = $state(null);
  let error = $state('');
  let loadError = $state('');
  let ending = $state(null);
  let busy = $state(false);
  // Ticks so the durations count up without asking again.
  let now = $state(Date.now() / 1000);
  // This browser's viewer tabs, by tab: { tab, device, name, since }.
  let mine = $state({});

  async function load() {
    try {
      sessions = (await api('GET', '/sessions')).sessions;
      loadError = '';
    } catch (e) {
      loadError = e.message;
    }
  }

  // Asked again every few seconds while this page is in view, and not when
  // the tab is hidden.
  $effect(() => {
    load();
    const every = setInterval(() => {
      now = Date.now() / 1000;
      if (!document.hidden && Math.floor(now) % 4 === 0) load();
    }, 1000);
    const back = () => { if (!document.hidden) load(); };
    document.addEventListener('visibilitychange', back);
    return () => { clearInterval(every); document.removeEventListener('visibilitychange', back); };
  });

  // The viewer tabs say when they're in and when they're gone, and answer
  // when asked.
  let channel = null;
  $effect(() => {
    if (!('BroadcastChannel' in window)) return;
    channel = new BroadcastChannel('periscope-sessions');
    channel.onmessage = ({ data }) => {
      if (data?.type === 'open') mine = { ...mine, [data.tab]: data };
      else if (data?.type === 'closed') {
        const { [data.tab]: _, ...rest } = mine;
        mine = rest;
      }
    };
    channel.postMessage({ type: 'who' });
    return () => { channel.close(); channel = null; };
  });

  const yours = $derived(Object.values(mine).sort((a, b) => a.since - b.since));
  // The server's list, less what's already under Yours (this person's own
  // on a computer open here; others on it, Together, stay listed).
  const others = $derived((sessions ?? []).filter((s) => !((s.you ?? true) && yours.some((y) => y.device === s.device_id))));
  // How many are on each computer: whoever's in control is said where
  // there's more than one.
  const onEach = $derived((sessions ?? []).reduce((m, s) => m.set(s.device_id, (m.get(s.device_id) ?? 0) + 1), new Map()));

  const length = (since) => {
    const s = Math.max(0, Math.floor(now - since));
    if (s < 60) return t('evSeconds', { n: s });
    if (s < 3600) return t('evMinutes', { n: Math.floor(s / 60) });
    const h = Math.floor(s / 3600);
    const m = Math.floor((s % 3600) / 60);
    return m ? t('evHoursMinutes', { h, m }) : t('evHours', { h });
  };

  // One of yours: its tab disconnects, and says it's gone.
  // One of this browser's own: asked first when Settings says to, as the
  // app's Sessions.
  let leaving = $state(null);
  function leave(y, asked = false) {
    if (!asked && confirmDisconnect()) { leaving = y; return; }
    channel?.postMessage({ type: 'end', tab: y.tab });
    toast(t('sessionsDisconnectedFrom', { host: y.name }));
  }

  async function end(close) {
    busy = true;
    try {
      // One person's alone where the computer can (Together).
      await api('POST', `/devices/${ending.device_id}/disconnect${ending.alone === false ? `?who=${encodeURIComponent(ending.viewer)}` : ''}`);
      toast(t('sessionsEnded'));
      close();
      // The computer says it's free a moment later.
      setTimeout(load, 1500);
      await load();
    } catch (e) {
      error = e.message;
      close();
    }
    busy = false;
  }
</script>

<PageHead title={t('navSessions')} intro={admin ? t('sessionsIntroAdmin') : t('sessionsIntroMember')} />

{#if error}<p class="error" role="alert">{error}</p>{/if}

<!-- Side by side on a wide page, as the app's columns; stacked on a phone. -->
<div class="cols">
<section aria-labelledby="yours">
  <h2 id="yours">{t('sessionsYours')}</h2>
  {#if yours.length}
    <ul class="list">
      {#each yours as y (y.tab)}
        <li>
          <span class="tile"><Icon name="screencast" size={20} /></span>
          <div class="what">
            <span class="name">{y.name}</span>
            <span class="sub">{t('sessionsInAnotherTab')}</span>
          </div>
          <span class="time">{length(y.since)}</span>
          <button class="button small" type="button" onclick={() => leave(y)}>{t('commonDisconnect')}</button>
        </li>
      {/each}
    </ul>
  {:else}
    <Empty compact icon="stack" title={t('sessionsNothingOpen')}>
      {t('sessionsNothingOpenBody')}
      {#snippet action()}<button class="button primary" type="button" onclick={onShowComputers}>{t('sessionsGoToHosts')}</button>{/snippet}
    </Empty>
  {/if}
</section>

<section aria-labelledby="others">
  <h2 id="others">{admin ? t('sessionsEveryone') : t('sessionsOnYourComputers')}</h2>
  <!-- A refresh that failed: said over the list it last had, with Try
       Again; the list stays (the app's the same). -->
  {#if loadError}<LoadError error={loadError} onRetry={load} />{/if}
  {#if !sessions}
    {#if !loadError}<Spinner />{/if}
  {:else if others.length}
    <ul class="list">
      {#each others as s (`${s.device_id} ${s.viewer}`)}
        <li>
          <OsBadge id={s.os} size={40} />
          <div class="what">
            <span class="name">{s.viewer}</span>
            <span class="sub">{t('sessionsOn', { device: s.device })}{s.control && onEach.get(s.device_id) > 1 ? `, ${t('sessionsInControl')}` : ''}{admin ? `, ${s.owner}` : ''}</span>
          </div>
          <span class="time">{length(s.since)}</span>
          <button class="button small" type="button" onclick={() => (ending = s)}>{t('sessionsEnd')}</button>
        </li>
      {/each}
    </ul>
  {:else}
    <Empty compact icon="stack" title={t('sessionsNobodyElse')} />
  {/if}
</section>
</div>

{#if leaving}
  <DisconnectConfirm host={leaving.name} onStay={() => (leaving = null)} onDisconnect={() => { const y = leaving; leaving = null; leave(y, true); }} />
{/if}

{#if ending}
  <Modal title={t('sessionsEndTitle')} onClose={() => (ending = null)}>
    {#snippet children()}
      <p class="muted">{t('sessionsEndBody', { viewer: ending.viewer, device: ending.device })} {t('sessionsEndForGood')}</p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button danger" type="button" disabled={busy} onclick={() => end(close)}>{t('sessionsEnd')}</button>
    {/snippet}
  </Modal>
{/if}

<style>
  section { display: flex; flex-direction: column; gap: var(--s2); margin-bottom: var(--s5); min-width: 0; }
  .cols { display: grid; grid-template-columns: minmax(0, 1fr); column-gap: var(--s5); align-items: start; }
  @media (min-width: 1240px) { .cols { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
  h2 { font-size: var(--fs-meta); font-weight: 600; color: var(--text-2); margin: 0 var(--s1); }
  .list { list-style: none; margin: 0; padding: 0; border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); overflow: hidden; }
  li { display: flex; align-items: center; gap: 14px; padding: var(--s3) 18px; border-bottom: 1px solid var(--border); }
  li:last-child { border-bottom: 0; }
  .tile { width: 40px; height: 40px; border-radius: 50%; background: var(--raised); display: grid; place-items: center; color: var(--text-2); flex: none; }
  .what { display: flex; flex-direction: column; min-width: 0; flex-grow: 1; gap: 2px; }
  .name { font-weight: 600; overflow-wrap: anywhere; }
  .sub { font-size: var(--fs-meta); color: var(--text-2); overflow-wrap: anywhere; }
  .time { font-variant-numeric: tabular-nums; color: var(--text-2); font-size: var(--fs-body); white-space: nowrap; }
  /* Its title on a line of its own, then the sentence, as the app's row. */
  @media (max-width: 520px) { li { flex-wrap: wrap; } .time { margin-left: auto; } }
</style>
