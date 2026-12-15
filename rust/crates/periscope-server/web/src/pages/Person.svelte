<!-- One person (admins), as the app's page has them: their role, the facts
     (computers, two-step, last active, joined), their own computers, what
     they did lately, and what an admin can do for them as labeled buttons,
     with Remove apart at the end. -->
<script>
  import Avatar from '../lib/Avatar.svelte';
  import PageHead from '../lib/PageHead.svelte';
  import Empty from '../lib/Empty.svelte';
  import { api } from '../lib/api.js';
  import { t } from '../lib/i18n.js';
  import { ago, until } from '../lib/time.js';
  import { describe } from '../lib/events.js';
  import { removalLines } from '../lib/removal.js';
  import Copy from '../lib/Copy.svelte';
  import Icon from '../lib/Icon.svelte';
  import Modal from '../lib/Modal.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import StatusDot from '../lib/StatusDot.svelte';
  import { toast } from '../lib/toast.svelte.js';
  import ExportActivity from '../lib/ExportActivity.svelte';

  let { id, onBack, onOpen } = $props();

  let p = $state(null);

  // The rest of their activity, in Activity kept to them.
  function seeAll(e) {
    e.preventDefault();
    history.pushState(null, '', `/activity?person=${id}&name=${encodeURIComponent(p?.name ?? '')}`);
    dispatchEvent(new PopStateEvent('popstate'));
  }
  let admins = $state(0);
  let computers = $state([]);
  let activity = $state([]);
  let loadError = $state('');
  let busy = $state(false);
  let promoting = $state(false);
  let unlocking = $state(false);
  // What Remove takes with it, counted by the server when asked (null
  // from an older server: the general sentence).
  let removing = $state(false);
  let removal = $state(null);
  let resetLink = $state(null);
  let moreActivity = $state(false);
  // Export Activity, kept to this person (their page's Export Activity).
  let exporting = $state(false);

  async function load() {
    try {
      const [people, devices, events] = await Promise.all([
        api('GET', '/people'),
        api('GET', '/devices'),
        api('GET', `/activity?person=${id}`),
      ]);
      p = people.people.find((x) => x.id === id) ?? null;
      // Only when the server says it's theirs: an older one answers with
      // everyone's.
      if (events.person !== id) events.events = [];
      admins = people.people.filter((x) => x.role === 'admin').length;
      computers = devices.devices.filter((d) => d.owner_id === id && !d.temporary);
      // The same thing in a row is one line with a count, as in Activity.
      const folded = [];
      for (const e of events.events) {
        const text = describe(e).text;
        if (folded.at(-1)?.text === text) folded.at(-1).count++;
        else folded.push({ e, text, count: 1 });
      }
      activity = folded.slice(0, 8);
      // More than shown: folded past the page's few lines, or more on the
      // server than it sent (the app's the same).
      moreActivity = folded.length > 8 || (events.person === id && events.more === true);
      loadError = p ? '' : t('personGone');
    } catch (e) {
      loadError = e.message;
    }
  }
  $effect(() => { load(); });

  const onlyAdmin = $derived(p?.role === 'admin' && admins <= 1);

  async function act(fn) {
    busy = true;
    try {
      await fn();
    } catch (e) {
      toast(e.message, { error: true });
    }
    busy = false;
  }

  // Making someone an admin is asked first; stepping down applies at once,
  // with Undo.
  const setRole = (role) => act(async () => {
    await api('PATCH', `/people/${id}`, { role });
    await load();
    if (role === 'member') {
      toast(t('peopleMadeMember', { name: p.name }), { action: { label: t('activityUndo'), run: () => act(async () => { await api('PATCH', `/people/${id}`, { role: 'admin' }); await load(); }) } });
    } else toast(t('peopleRoleChanged'));
  });
  const makeReset = () => act(async () => { resetLink = await api('POST', `/people/${id}/reset`); });
  const turnOffTwoStep = (close) => act(async () => {
    await api('DELETE', `/people/${id}/two-step`);
    toast(t('peopleTwoStepTurnedOff'));
    close();
    await load();
  });
  const askRemove = () => act(async () => {
    try {
      removal = await api('GET', `/people/${id}/removal`);
    } catch (e) {
      if (e.status !== 404 || e.data?.error) throw e;
      removal = null;
    }
    removing = true;
  });
  const remove = (close) => act(async () => {
    const gone = await api('DELETE', `/people/${id}`);
    toast(t('peopleRemoved', { count: gone?.moved ?? 0 }));
    close();
    onBack();
  });
</script>

{#if loadError || !p}
  <PageHead back={t('managePeople')} backHref="/people" {onBack} title="" />
  {#if loadError}<LoadError error={loadError} onRetry={load} />{:else}<Spinner />{/if}
{:else}
  {@const status = (d) => (d.online ? 'online' : d.can_wake ? 'asleep' : 'offline')}
  {@const word = { online: t('statusOnline'), asleep: t('statusAsleep'), offline: t('statusOffline') }}
  <PageHead back={t('managePeople')} backHref="/people" {onBack} title={p.you ? `${p.name} (${t('peopleYou')})` : p.name} intro={p.username}>
    {#snippet leading()}<Avatar name={p.name} id={p.id} picture={p.picture} size={56} />{/snippet}
    {#snippet actions()}<span class="pill" class:admin={p.role === 'admin'}>{p.role === 'admin' ? t('peopleRoleAdmin') : t('peopleRoleMember')}</span>{/snippet}
  </PageHead>

  <!-- Two columns on a wide page (their computers and activity; beside
       them the facts and what can be done), one on a phone in this order:
       facts, computers, activity, actions, Remove (the app's the same). -->
  <div class="layout">
    <div class="main">
      <section aria-labelledby="theirs">
        <h2 id="theirs">{t('personComputers')}</h2>
        {#if computers.length}
          <ul class="list">
            {#each computers as d (d.id)}
              <li><button type="button" onclick={() => onOpen(d.id)}>
                <span class="dot"><StatusDot status={status(d)} /></span>
                <span class="grow">{d.name}</span><span class="muted small">{word[status(d)]}</span><Icon name="caret-right" size={18} />
              </button></li>
            {/each}
          </ul>
        {:else}
          <Empty compact icon="monitor" title={t('personNoComputers')} />
        {/if}
      </section>

      <section aria-labelledby="lately">
        <h2 id="lately">{t('personActivity')}</h2>
        {#if activity.length}
          <ul class="list">
            {#each activity as { e, text, count } (e.id)}
              <li><span class="grow">{text}{#if count > 1}<span class="muted">, {t('activityTimes', { count })}</span>{/if}</span><span class="muted small">{ago(e.at, false)}</span></li>
            {/each}
          </ul>
          <div class="links">
            {#if moreActivity}
              <a class="all" href="/activity?person={id}&name={encodeURIComponent(p?.name ?? '')}" onclick={seeAll}>{t('personSeeAllActivity')}</a>
            {/if}
            <button class="all" type="button" onclick={() => (exporting = true)}><Icon name="tray-arrow-up" size={16} />{t('activityExportTitle')}</button>
          </div>
        {:else}
          <Empty compact icon="clock-counter-clockwise" title={t('personNoActivity')} />
        {/if}
      </section>
    </div>

    <div class="side">
      <div class="side-top">
        <dl class="facts">
          <dt>{t('peopleRole')}</dt><dd>{p.role === 'admin' ? t('peopleRoleAdmin') : t('peopleRoleMember')}</dd>
          <dt>{t('peopleComputersLabel')}</dt><dd>{p.computers}</dd>
          <dt>{t('peopleTwoStepLabel')}</dt><dd>{p.two_step ? t('peopleOn') : t('peopleOff')}</dd>
          <dt>{t('peopleLastActiveLabel')}</dt><dd>{p.last_active ? ago(p.last_active, false) : t('manageNever')}</dd>
          {#if p.created}<dt>{t('peopleJoined')}</dt><dd>{ago(p.created, false)}</dd>{/if}
        </dl>
      </div>

      <div class="side-end">
      <div class="actions">
        {#if !p.you}
          <button class="button" type="button" disabled={busy || onlyAdmin} title={onlyAdmin ? t('peopleOnlyAdmin') : undefined}
            onclick={() => (p.role === 'admin' ? setRole('member') : (promoting = true))}>
            <Icon name="user-gear" size={18} />{p.role === 'admin' ? t('peopleMakeMember') : t('peopleMakeAdmin')}</button>
        {/if}
        <button class="button" type="button" disabled={busy} onclick={makeReset}><Icon name="lock-open" size={18} />{t('peopleResetLink')}</button>
        {#if p.two_step && !p.you}
          <button class="button" type="button" disabled={busy} onclick={() => (unlocking = true)}><Icon name="shield-slash" size={18} />{t('peopleTwoStepOff')}</button>
        {/if}
      </div>
      {#if onlyAdmin}<p class="muted small only">{t('peopleOnlyAdmin')}</p>{/if}

      {#if !p.you}
        <section class="danger-zone" aria-labelledby="remove">
          <h2 id="remove">{t('peopleRemove')}</h2>
          <div class="row"><span class="mark" aria-hidden="true"><Icon name="minus-circle" size={17} /></span><span class="grow">{t('peopleRemoveBody')}</span>
            <button class="button danger" type="button" disabled={busy} onclick={askRemove}>{t('manageRemove')}</button></div>
        </section>
      {/if}
      </div>
    </div>
  </div>
{/if}

{#if promoting}
  <Modal title={t('peopleMakeAdminTitle', { name: p.name })} onClose={() => (promoting = false)}>
    {#snippet children()}<p class="muted">{t('peopleMakeAdminBody')}</p>{/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button primary" type="button" disabled={busy} onclick={() => { close(); setRole('admin'); }}>{t('peopleMakeAdmin')}</button>
    {/snippet}
  </Modal>
{/if}

{#if resetLink}
  <Modal title={t('peopleResetTitle')} onClose={() => (resetLink = null)}>
    {#snippet children()}
      <p class="muted">{t('peopleResetBody', { name: p.name })}{resetLink.emailed ? ` ${t('peopleResetEmailed')}` : ''}</p>
      <Copy label={t('peopleResetTitle')} value={resetLink.url} />
      <p class="muted small">{t('peopleLinkWorksOnce', { when: until(resetLink.expires) })}</p>
    {/snippet}
    {#snippet footer(close)}<button class="button primary" type="button" onclick={close}>{t('manageDone')}</button>{/snippet}
  </Modal>
{/if}

{#if unlocking}
  <Modal title={t('peopleTwoStepOffTitle', { name: p.name })} onClose={() => (unlocking = false)}>
    {#snippet children()}<p class="muted">{t('peopleTwoStepOffBody')}</p>{/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button danger" type="button" disabled={busy} onclick={() => turnOffTwoStep(close)}>{t('manageTurnOff')}</button>
    {/snippet}
  </Modal>
{/if}

{#if removing}
  <Modal title={t('peopleRemoveTitle', { name: p.name })} onClose={() => (removing = false)}>
    {#snippet children()}{#each removalLines(removal) as line}<p class="muted">{line}</p>{/each}{/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button danger" type="button" disabled={busy} onclick={() => remove(close)}>{t('manageRemove')}</button>
    {/snippet}
  </Modal>
{/if}

{#if exporting && p}<ExportActivity filter={{ kinds: [], q: '', person: Number(id) }} person={p.name} onClose={() => (exporting = false)} />{/if}

<style>
  .pill { padding: 3px 10px; border-radius: 999px; background: var(--high); color: var(--text-2); font-size: var(--fs-meta); font-weight: 600; white-space: nowrap; }
  .pill.admin { background: var(--accent-muted); color: var(--accent); }
  /* One column: the facts, computers, activity, then what can be done. */
  .layout { display: flex; flex-direction: column; }
  .main, .side { display: contents; }
  .side-top { order: 1; }
  .main > section { order: 2; }
  .side-end { order: 3; }
  .facts { display: grid; grid-template-columns: 160px 1fr; gap: 0; margin: 0 0 var(--s5); border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); overflow: hidden; }
  .facts dt, .facts dd { margin: 0; padding: var(--s3) var(--s4); border-bottom: 1px solid var(--border); font-size: var(--fs-body); }
  .facts dt { color: var(--text-2); }
  .facts dt:last-of-type, .facts dd:last-of-type { border-bottom: 0; }
  section { margin-bottom: var(--s5); }
  h2 { font-size: var(--fs-meta); font-weight: 600; color: var(--text-2); margin: 0 var(--s1) var(--s2); }
  .list { list-style: none; margin: 0; padding: 0; border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); overflow: hidden; }
  .list li { display: flex; align-items: center; gap: var(--s3); min-height: 52px; padding: 0 var(--s4); border-bottom: 1px solid var(--border); font-size: var(--fs-body); }
  .list li:last-child { border-bottom: 0; }
  .list li button { display: flex; align-items: center; gap: var(--s3); width: 100%; min-height: 52px; padding: 0; border: 0; background: none; color: inherit; font: inherit; cursor: pointer; text-align: left; }
  .list li button :global(svg:last-child) { color: var(--text-3); }
  .dot { display: inline-flex; justify-content: center; width: 30px; flex: none; }
  .grow { flex: 1; min-width: 0; overflow-wrap: anywhere; font-weight: 500; }
  .all { display: inline-flex; align-items: center; gap: 6px; min-height: 44px; margin-top: var(--s1); color: var(--accent); font-weight: 600; font-size: var(--fs-body); }
  .links { display: flex; flex-wrap: wrap; gap: 0 var(--s5); }
  button.all { padding: 0; border: 0; background: none; font: inherit; font-weight: 600; cursor: pointer; }
  button.all:hover { text-decoration: underline; }
  .actions { display: flex; flex-wrap: wrap; gap: var(--s2); margin-bottom: var(--s5); }
  .only { margin: calc(-1 * var(--s3)) 0 var(--s5); }
  .small { font-size: var(--fs-meta); }
  .danger-zone .row { display: flex; align-items: center; gap: var(--s3); padding: var(--s3) var(--s4); border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); }
  .danger-zone .grow { font-weight: 400; }
  .mark { display: inline-flex; align-items: center; justify-content: center; flex: none; width: 30px; height: 30px; border-radius: var(--r-sm); background: var(--high); color: var(--danger); }
  /* Two columns on a wide page: computers and activity, and beside them
     the facts, the actions and Remove (as the app's). */
  @media (min-width: 1240px) {
    .layout { display: grid; grid-template-columns: minmax(0, 3fr) minmax(0, 2fr); column-gap: var(--s5); align-items: start; }
    .main, .side { display: block; }
    /* Level with the first card beside it, under its heading. */
    .side-top { padding-top: 26px; }
  }
  @media (max-width: 520px) { .facts { grid-template-columns: 1fr; } .facts dt { padding-bottom: 0; border-bottom: 0; } }
</style>
