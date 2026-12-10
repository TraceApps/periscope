<!-- One person (admins), as the app's page has them: their role, the facts
     (computers, two-step, last active, joined), their own computers, what
     they did lately, and what an admin can do for them as labeled buttons,
     with Remove apart at the end. -->
<script>
  import Avatar from '../lib/Avatar.svelte';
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

<button class="back tall-hit" type="button" onclick={onBack}><Icon name="arrow-left" size={18} />{t('managePeople')}</button>

{#if loadError}
  <LoadError error={loadError} onRetry={load} />
{:else if !p}
  <Spinner />
{:else}
  <header class="hero">
    <Avatar name={p.name} id={p.id} picture={p.picture} size={56} />
    <div class="who">
      <h1>{p.name}{#if p.you}<span class="you">({t('peopleYou')})</span>{/if}</h1>
      <span class="muted">{p.username}</span>
    </div>
    <span class="pill" class:admin={p.role === 'admin'}>{p.role === 'admin' ? t('peopleRoleAdmin') : t('peopleRoleMember')}</span>
  </header>

  <dl class="facts">
    <dt>{t('peopleRole')}</dt><dd>{p.role === 'admin' ? t('peopleRoleAdmin') : t('peopleRoleMember')}</dd>
    <dt>{t('peopleComputersLabel')}</dt><dd>{p.computers}</dd>
    <dt>{t('peopleTwoStepLabel')}</dt><dd>{p.two_step ? t('peopleOn') : t('peopleOff')}</dd>
    <dt>{t('peopleLastActiveLabel')}</dt><dd>{p.last_active ? ago(p.last_active, false) : t('manageNever')}</dd>
    {#if p.created}<dt>{t('peopleJoined')}</dt><dd>{ago(p.created, false)}</dd>{/if}
  </dl>

  <section aria-labelledby="theirs">
    <h2 id="theirs">{t('personComputers')}</h2>
    {#if computers.length}
      <ul class="list">
        {#each computers as d (d.id)}
          <li><button type="button" onclick={() => onOpen(d.id)}>
            <StatusDot status={d.online ? 'online' : d.can_wake ? 'asleep' : 'offline'} />
            <span class="grow">{d.name}</span><Icon name="caret-right" size={18} />
          </button></li>
        {/each}
      </ul>
    {:else}
      <p class="none">{t('personNoComputers')}</p>
    {/if}
  </section>

  <section aria-labelledby="lately">
    <h2 id="lately">{t('personActivity')}</h2>
    {#if activity.length}
      <ul class="list">
        {#each activity as { e, text, count } (e.id)}
          <li><span class="grow">{text}{#if count > 1}<span class="muted"> · {t('activityTimes', { count })}</span>{/if}</span><span class="muted small">{ago(e.at, false)}</span></li>
        {/each}
      </ul>
      {#if moreActivity}
        <a class="all" href="/activity?person={id}&name={encodeURIComponent(p?.name ?? '')}" onclick={seeAll}>{t('personSeeAllActivity')}</a>
      {/if}
    {:else}
      <p class="none">{t('personNoActivity')}</p>
    {/if}
  </section>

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
  {#if onlyAdmin}<p class="muted small">{t('peopleOnlyAdmin')}</p>{/if}

  {#if !p.you}
    <section class="danger-zone" aria-labelledby="remove">
      <h2 id="remove">{t('peopleRemove')}</h2>
      <div class="row"><span class="muted">{t('peopleRemoveBody')}</span>
        <button class="button danger" type="button" disabled={busy} onclick={askRemove}>{t('manageRemove')}</button></div>
    </section>
  {/if}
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

<style>
  /* The way back, above the title, as every sub-page's (PageHead). */
  .back { display: inline-flex; align-items: center; gap: 6px; margin-bottom: var(--s3); padding: 0; border: 0; background: none; color: var(--text-2);
    font: inherit; font-weight: 500; cursor: pointer; }
  .back:hover { color: var(--accent); }
  .hero { display: flex; align-items: center; gap: var(--s4); margin-bottom: 20px; max-width: 720px; }
  .who { display: flex; flex-direction: column; gap: 2px; min-width: 0; flex: 1; }
  h1 { margin: 0; font-size: var(--fs-page); overflow-wrap: anywhere; }
  .you { margin-left: var(--s2); font-size: var(--fs-name); font-weight: 500; color: var(--text-2); }
  .pill { padding: 3px 10px; border-radius: 999px; background: var(--high); color: var(--text-2); font-size: var(--fs-meta); font-weight: 600; }
  .pill.admin { background: var(--accent-muted); color: var(--accent); }
  .facts { display: grid; grid-template-columns: 160px 1fr; gap: 0; max-width: 720px; margin: 0 0 var(--s5); border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); overflow: hidden; }
  .facts dt, .facts dd { margin: 0; padding: var(--s3) var(--s4); border-bottom: 1px solid var(--border); font-size: var(--fs-body); }
  .facts dt { color: var(--text-2); }
  .facts dt:last-of-type, .facts dd:last-of-type { border-bottom: 0; }
  section { max-width: 720px; margin-bottom: var(--s5); }
  h2 { font-size: var(--fs-body); margin: 0 2px 10px; }
  .list { list-style: none; margin: 0; padding: 0; border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); overflow: hidden; }
  .list li { display: flex; align-items: center; gap: var(--s3); min-height: 48px; padding: 0 var(--s4); border-bottom: 1px solid var(--border); font-size: var(--fs-body); }
  .list li:last-child { border-bottom: 0; }
  .list li button { display: flex; align-items: center; gap: var(--s3); width: 100%; min-height: 48px; padding: 0; border: 0; background: none; color: inherit; font: inherit; cursor: pointer; text-align: left; }
  .grow { flex: 1; min-width: 0; overflow-wrap: anywhere; }
  .all { display: inline-flex; align-items: center; min-height: 44px; margin-top: var(--s1); color: var(--accent); font-weight: 600; font-size: var(--fs-body); }
  .none { margin: 0; padding: 14px var(--s4); border: 1px dashed var(--border); border-radius: var(--r-md); color: var(--text-2); font-size: var(--fs-body); }
  .actions { display: flex; flex-wrap: wrap; gap: var(--s2); max-width: 720px; margin-bottom: var(--s2); }
  .small { font-size: var(--fs-meta); }
  .danger-zone .row { display: flex; align-items: center; justify-content: space-between; gap: var(--s4); flex-wrap: wrap; padding: 14px var(--s4); border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); }
  @media (max-width: 520px) { .facts { grid-template-columns: 1fr; } .facts dt { padding-bottom: 0; border-bottom: 0; } }
</style>
