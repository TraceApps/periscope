<!-- Who can sign in (admins): their roles, invites still waiting, and
     password resets. Nobody here ever sees or sets a password. -->
<script>
  import PageHead from '../lib/PageHead.svelte';
  import Avatar from '../lib/Avatar.svelte';
  import { api } from '../lib/api.js';
  import { t } from '../lib/i18n.js';
  import { ago, until } from '../lib/time.js';
  import Copy from '../lib/Copy.svelte';
  import CopyButton from '../lib/CopyButton.svelte';
  import ChoiceCards from '../lib/ChoiceCards.svelte';
  import { personLine } from '../lib/admin-words.js';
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

<PageHead title={t('managePeople')} intro={summary}>
  {#snippet actions()}
    <button class="button primary label-wide" type="button" aria-label={t('peopleInvite')} title={t('peopleInvite')}
      onclick={() => { inviting = true; made = null; role = 'member'; inviteEmail = ''; inviteError = ''; }}>
      <Icon name="user-plus" size={18} /><span class="label">{t('peopleInvite')}</span>
    </button>
  {/snippet}
</PageHead>

{#if error}<p class="error" role="alert">{error}</p>{/if}
{#if loadError}<LoadError error={loadError} onRetry={load} />{:else if !people}<Spinner />{/if}

{#if invites.length}
  <!-- Each invite waiting as one compact row (nobody reads its link by
       eye): who it's for and until when, then Copy Link and Cancel Invite,
       labeled where there's room and icons on a phone (the app's). -->
  <section class="invites" aria-labelledby="waiting">
    <h2 id="waiting" class="section">{t('peopleInvites')}</h2>
    <ul class="card-list">
      {#each invites as i (i.token)}
        <li class="invite">
          <span class="tile" aria-hidden="true"><Icon name="user-plus" size={17} /></span>
          <div class="stack">
            <span class="title">{t('peopleInviteFor', { role: i.role === 'admin' ? t('evRoleAdmin') : t('evRoleMember') })}</span>
            <span class="sub">{t('peopleInviteExpires', { by: i.by, when: until(i.expires) })}</span>
          </div>
          <div class="invite-actions wide-only">
            <CopyButton value={i.url} label={t('peopleCopyLink')} />
            <button class="button small" type="button" disabled={busy} onclick={() => cancelInvite(i.token)}>{t('peopleInviteCancel')}</button>
          </div>
          <div class="invite-actions narrow-only">
            <CopyButton icon value={i.url} label={t('peopleCopyLink')} />
            <button class="icon-button" type="button" disabled={busy} aria-label={t('peopleInviteCancel')} title={t('peopleInviteCancel')}
              onclick={() => cancelInvite(i.token)}><Icon name="user-minus" size={20} /></button>
          </div>
        </li>
      {/each}
    </ul>
  </section>
{/if}

{#if people}
  <!-- Everyone: the table on a wide page (Person, Role, Computers, Last
       Active), a row per person on a phone with the role beside the name
       and the rest on a line under it (the app's). A list of links, each
       opening the person's page; the headings are for the eye. -->
  <div class="table">
    <div class="row header" aria-hidden="true">
      <span>{t('peoplePerson')}</span><span>{t('peopleRole')}</span>
      <span>{t('peopleComputersLabel')}</span><span>{t('peopleLastActiveLabel')}</span>
      <span></span>
    </div>
    {#each people as p (p.id)}
      {@const role = p.role === 'admin' ? t('peopleRoleAdmin') : t('peopleRoleMember')}
      <a class="row" href="/people/{p.id}" onclick={(e) => { e.preventDefault(); onOpen(p.id); }}>
        <div class="person">
          <Avatar name={p.name} id={p.id} picture={p.picture} size={38} />
          <div class="stack">
            <span class="name">{p.name}<span class="pill narrow-only" class:admin={p.role === 'admin'}>{role}</span>{#if p.you}<span class="tag-pill accent">{t('peopleYou')}</span>{/if}{#if p.two_step}<span class="tag-pill" title={t('peopleTwoStepLabel')}><Icon name="shield-check" size={12} />{t('peopleTwoStep')}</span>{/if}</span>
            <span class="sub wide-only">{p.username}</span>
            <span class="sub narrow-only">{personLine(p)}</span>
          </div>
        </div>
        <span class="wide-only"><span class="pill" class:admin={p.role === 'admin'}>{role}</span></span>
        <span class="sub wide-only"><span class="visually-hidden">{t('peopleComputersLabel')}: </span>{p.computers}</span>
        <span class="sub wide-only"><span class="visually-hidden">{t('peopleLastActiveLabel')}: </span>{p.last_active ? ago(p.last_active) : t('manageNever')}</span>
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
        <ChoiceCards legend={t('peopleRole')} value={role} onchange={(v) => (role = v)} options={[
          { value: 'member', title: t('peopleRoleMember'), body: t('peopleRoleMemberBody') },
          { value: 'admin', title: t('peopleRoleAdmin'), body: t('peopleRoleAdminBody') },
        ]} />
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
  .error { margin-bottom: var(--s4); }
  .invites { margin-bottom: var(--s5); }
  .section { margin: 0 var(--s1) var(--s2); font-size: var(--fs-meta); font-weight: 600; color: var(--text-2); }
  .card-list { list-style: none; margin: 0; padding: 0; border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); overflow: hidden; }
  .invite { display: flex; align-items: center; gap: var(--s3); min-height: 64px; padding: var(--s3) var(--s3) var(--s3) var(--s4); border-bottom: 1px solid var(--border); }
  .invite:last-child { border-bottom: 0; }
  .invite .stack { flex: 1; }
  .tile { display: inline-flex; align-items: center; justify-content: center; flex: none; width: 30px; height: 30px; border-radius: var(--r-sm);
    background: var(--high); color: var(--text-2); }
  .title { font-size: var(--fs-body); font-weight: 500; }
  .invite-actions { display: flex; align-items: center; gap: var(--s2); flex: none; }
  .table { border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); overflow: hidden; }
  .row { display: grid; grid-template-columns: 2.4fr 1.2fr 1fr 1fr 40px; align-items: center; gap: var(--s4);
    min-height: 72px; padding: var(--s3) 20px; border-bottom: 1px solid var(--border); font-size: var(--fs-body); color: inherit; text-decoration: none; }
  a.row:hover { background: var(--high); }
  a.row:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .pill { padding: 3px 10px; border-radius: 999px; background: var(--high); color: var(--text-2); font-size: var(--fs-meta); font-weight: 600; }
  .pill.admin { background: var(--accent-muted); color: var(--accent); }
  .go { display: flex; justify-content: flex-end; color: var(--text-3); }
  .row:last-child { border-bottom: 0; }
  .row.header { min-height: 44px; padding: 0 20px; font-size: var(--fs-caption); font-weight: 600; color: var(--text-3); }
  .person { display: flex; align-items: center; gap: 14px; min-width: 0; }
  .stack { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
  .name { font-size: var(--fs-name); font-weight: 600; display: flex; align-items: center; gap: var(--s1) var(--s2); flex-wrap: wrap; }
  .sub { font-size: var(--fs-meta); color: var(--text-2); }
  .hint { font-size: var(--fs-meta); color: var(--text-3); }
  .narrow-only { display: none; }

  /* A phone, or a pane that narrow: a row per person, as the app's. */
  @media (max-width: 900px) {
    .row.header { display: none; }
    .row { grid-template-columns: minmax(0, 1fr) auto; padding: var(--s3) var(--s4); gap: var(--s3); min-height: 64px; }
    .person { gap: var(--s3); }
    .wide-only { display: none; }
    .narrow-only { display: inline-flex; }
    span.sub.narrow-only { display: block; }
  }
  @media (max-width: 600px) {
    .invite-actions.wide-only { display: none; }
    .invite-actions.narrow-only { display: flex; gap: 0; }
  }
  @media (min-width: 601px) and (max-width: 900px) {
    .invite-actions.wide-only { display: flex; }
    .invite-actions.narrow-only { display: none; }
  }
</style>
