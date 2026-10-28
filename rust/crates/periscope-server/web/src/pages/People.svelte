<!-- Who can sign in (admins): their roles, invites still waiting, and
     password resets. Nobody here ever sees or sets a password. -->
<script>
  import Avatar from '../lib/Avatar.svelte';
  import { api } from '../lib/api.js';
  import { t } from '../lib/i18n.js';
  import { ago, until } from '../lib/time.js';
  import Copy from '../lib/Copy.svelte';
  import Icon from '../lib/Icon.svelte';
  import Modal from '../lib/Modal.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import { toast } from '../lib/toast.svelte.js';

  // onOpen(id): a person's page.
  let { onOpen } = $props();
  let people = $state(null);
  let invites = $state([]);
  let error = $state('');
  let loadError = $state('');
  // What a dialog is up for: 'invite', or a person being reset or removed.
  let inviting = $state(false);
  let role = $state('member');
  let inviteEmail = $state('');
  // Email is set up, so an invite can go to an inbox.
  let canEmail = $state(false);
  let made = $state(null);
  let busy = $state(false);

  async function load() {
    try {
      const r = await api('GET', '/people');
      people = r.people;
      invites = r.invites;
      loadError = '';
    } catch (e) {
      loadError = e.message;
    }
  }

  $effect(() => {
    load();
    api('GET', '/auth/providers').then((r) => (canEmail = r.can_reset)).catch(() => {});
  });


  const summary = $derived.by(() => {
    if (!people) return '';
    const n = people.length;
    const admins = people.filter((p) => p.role === 'admin').length;
    return t('peopleSummary', { people: t('healthPeople', { count: n }), admins: t('peopleAdminsCount', { count: admins }) });
  });

  async function act(fn) {
    busy = true;
    error = '';
    try {
      await fn();
    } catch (e) {
      error = e.message;
    }
    busy = false;
  }

  // A failure is said in the dialog, where the person is looking (as the
  // app's), not behind it.
  let inviteError = $state('');
  async function makeInvite() {
    busy = true;
    inviteError = '';
    try {
      made = await api('POST', '/invites', { role, email: inviteEmail });
      await load();
    } catch (e) {
      inviteError = e.message;
    }
    busy = false;
  }

  const cancelInvite = (token) => act(async () => {
    await api('DELETE', `/invites/${token}`);
    toast(t('peopleInviteCanceled'));
    await load();
  });

</script>

<div class="head">
  <div class="title">
    <h1>{t('managePeople')}</h1>
    <p class="muted">{summary}</p>
  </div>
  <button class="button primary" type="button" onclick={() => { inviting = true; made = null; role = 'member'; inviteEmail = ''; inviteError = ''; }}>
    <Icon name="user-plus" size={18} />{t('peopleInvite')}
  </button>
</div>

{#if error}<p class="error" role="alert">{error}</p>{/if}
{#if loadError}<LoadError error={loadError} onRetry={load} />{:else if !people}<Spinner />{/if}

{#if invites.length}
  <section class="invites" aria-labelledby="waiting">
    <h2 id="waiting">{t('peopleInvites')}</h2>
    {#each invites as i (i.token)}
      <div class="invite">
        <div class="stack">
          <span>{t('peopleInviteFor', { role: i.role === 'admin' ? t('evRoleAdmin') : t('evRoleMember') })}</span>
          <span class="sub">{t('peopleInviteExpires', { by: i.by, when: until(i.expires) })}</span>
        </div>
        <div class="inline-copy"><Copy label={t('peopleInviteLink')} value={i.url} /></div>
        <button class="button small" type="button" disabled={busy} onclick={() => cancelInvite(i.token)}>{t('peopleInviteCancel')}</button>
      </div>
    {/each}
  </section>
{/if}

{#if people}
  <!-- Each person: their initial, name and username, role, computers and
       when they were last about; their page, with what can be done for
       them, a click away (as the app's list). -->
  <!-- A list of links (each opens the person's page); the headings are for
       the eye, and each row says what they label. -->
  <div class="table">
    <div class="row header" aria-hidden="true">
      <span>{t('peoplePerson')}</span><span>{t('peopleRole')}</span>
      <span>{t('peopleComputersLabel')}</span><span>{t('peopleLastActiveLabel')}</span>
      <span></span>
    </div>
    {#each people as p (p.id)}
      <a class="row" href="/people/{p.id}" onclick={(e) => { e.preventDefault(); onOpen(p.id); }}>
        <div class="person">
          <Avatar name={p.name} id={p.id} picture={p.picture} size={38} />
          <div class="stack">
            <span class="name">{p.name}{#if p.you}<span class="tag-pill accent">{t('peopleYou')}</span>{/if}{#if p.two_step}<span class="tag-pill" title={t('peopleTwoStepLabel')}><Icon name="shield-check" size={12} />{t('peopleTwoStep')}</span>{/if}</span>
            <span class="sub">{p.username}</span>
          </div>
        </div>
        <span><span class="pill" class:admin={p.role === 'admin'}>{p.role === 'admin' ? t('peopleRoleAdmin') : t('peopleRoleMember')}</span></span>
        <span class="sub"><span class="visually-hidden">{t('peopleComputersLabel')}: </span>{p.computers}</span>
        <span class="sub"><span class="visually-hidden">{t('peopleLastActiveLabel')}: </span>{p.last_active ? ago(p.last_active) : t('manageNever')}</span>
        <span class="go" aria-hidden="true"><Icon name="caret-right" size={18} /></span>
      </a>
    {/each}
  </div>
{/if}

{#if inviting}
  <Modal title={t('peopleInvite')} onClose={() => (inviting = false)}>
    {#snippet children()}
      <!-- What happens with the link, before it's made too (the app's). -->
      <p class="muted">{t('peopleInviteBody')}{made?.emailed ? ` ${t('peopleInviteEmailed')}` : ''}</p>
      {#if made}
        <Copy label={t('peopleInviteLink')} value={made.url} />
        <p class="hint">{t('peopleLinkWorksOnce', { when: until(made.expires) })}</p>
      {:else}
        <fieldset>
          <legend>{t('peopleRole')}</legend>
          <label class="choice" class:on={role === 'member'}>
            <input type="radio" bind:group={role} value="member">
            <span><strong>{t('peopleRoleMember')}</strong><span class="muted">{t('peopleRoleMemberBody')}</span></span>
          </label>
          <label class="choice" class:on={role === 'admin'}>
            <input type="radio" bind:group={role} value="admin">
            <span><strong>{t('peopleRoleAdmin')}</strong><span class="muted">{t('peopleRoleAdminBody')}</span></span>
          </label>
        </fieldset>
        {#if canEmail}
          <div class="field">
            <label for="invite-email">{t('peopleInviteEmail')}</label>
            <input id="invite-email" type="email" bind:value={inviteEmail} autocomplete="off" aria-describedby="invite-email-hint">
            <p class="hint" id="invite-email-hint">{t('peopleInviteEmailHint')}</p>
          </div>
        {/if}
      {/if}
      {#if inviteError}<p class="error" role="alert">{inviteError}</p>{/if}
    {/snippet}
    {#snippet footer(close)}
      {#if made}
        <button class="button primary" type="button" onclick={close}>{t('manageDone')}</button>
      {:else}
        <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
        <button class="button primary" type="button" disabled={busy} onclick={makeInvite}>
          <Icon name="user-plus" size={18} />{t('peopleInviteMake')}</button>
      {/if}
    {/snippet}
  </Modal>
{/if}





<style>
  .head { display: flex; align-items: flex-end; justify-content: space-between; gap: var(--s5); margin-bottom: var(--s5); flex-wrap: wrap; }
  .title { display: flex; flex-direction: column; gap: 6px; }
  .error { margin-bottom: var(--s4); }
  .invites { display: flex; flex-direction: column; gap: 10px; margin-bottom: var(--s5); padding: var(--s4) 20px;
    border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); }
  .invites h2 { font-size: var(--fs-body); }
  .invite { display: grid; grid-template-columns: 220px minmax(0, 1fr) auto; gap: var(--s4); align-items: end; }
  .invite > * { min-width: 0; }
  .inline-copy :global(label) { position: absolute; width: 1px; height: 1px; overflow: hidden; clip: rect(0 0 0 0); }
  .table { border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); overflow: hidden; }
  .row { display: grid; grid-template-columns: 2.4fr 1.2fr 1fr 1fr 40px; align-items: center; gap: var(--s4);
    min-height: 72px; padding: 0 20px; border-bottom: 1px solid var(--border); font-size: var(--fs-body); color: inherit; text-decoration: none; }
  a.row:hover { background: var(--high); }
  a.row:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .pill { padding: 3px 10px; border-radius: 999px; background: var(--high); color: var(--text-2); font-size: var(--fs-meta); font-weight: 600; }
  .pill.admin { background: var(--accent-muted); color: var(--accent); }
  .go { display: flex; justify-content: flex-end; color: var(--text-3); }
  .row:last-child { border-bottom: 0; }
  .row.header { min-height: 44px; font-size: var(--fs-caption); font-weight: 600; color: var(--text-3); }
  .person { display: flex; align-items: center; gap: 14px; min-width: 0; }
  .stack { display: flex; flex-direction: column; gap: 3px; min-width: 0; }
  .name { font-size: var(--fs-body); font-weight: 600; display: flex; align-items: center; gap: 6px var(--s2); flex-wrap: wrap; }
  .sub { font-size: var(--fs-meta); color: var(--text-2); }
  .button.small { height: 38px; padding: 0 14px; font-size: var(--fs-body); border-radius: var(--r-sm); }
  fieldset { display: flex; flex-direction: column; gap: var(--s2); margin: 0; padding: 0; border: 0; }
  legend { margin-bottom: var(--s2); font-size: var(--fs-meta); font-weight: 600; }
  .choice { position: relative; display: flex; padding: var(--s3) 14px; border-radius: var(--r-md); border: 1px solid var(--border-strong);
    background: var(--surface); cursor: pointer; }
  .choice input { position: absolute; opacity: 0; pointer-events: none; }
  .choice > span { display: flex; flex-direction: column; gap: 2px; font-size: var(--fs-body); }
  .choice.on { border-color: var(--accent); background: var(--accent-muted); }
  .choice:has(input:focus-visible) { outline: 2px solid var(--accent); outline-offset: 2px; }
  .hint { font-size: var(--fs-meta); color: var(--text-3); }

  @media (max-width: 900px) {
    .row.header { display: none; }
    .row { grid-template-columns: 1fr auto; padding: 14px var(--s4); gap: 10px var(--s3); }
    .row > :nth-child(3), .row > :nth-child(4) { display: none; }
    .row > :nth-child(2) { grid-column: 1; }
    .go { grid-row: 1 / span 2; grid-column: 2; }
    .invite { grid-template-columns: minmax(0, 1fr); }
  }
</style>
