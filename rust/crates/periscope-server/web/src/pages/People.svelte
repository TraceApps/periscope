<!-- Who can sign in (admins): their roles, invites still waiting, and
     password resets. Nobody here ever sees or sets a password. -->
<script>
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
    return `${n} ${n === 1 ? 'person' : 'people'} · ${admins} ${admins === 1 ? 'admin' : 'admins'}`;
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

  const makeInvite = () => act(async () => {
    made = await api('POST', '/invites', { role, email: inviteEmail });
    await load();
  });

  const cancelInvite = (token) => act(async () => {
    await api('DELETE', `/invites/${token}`);
    toast('Invite canceled.');
    await load();
  });

</script>

<div class="head">
  <div class="title">
    <h1>People</h1>
    <p class="muted">{summary}</p>
  </div>
  <button class="button primary" type="button" onclick={() => { inviting = true; made = null; role = 'member'; }}>
    <Icon name="user-plus" size={18} />Invite Person
  </button>
</div>

{#if error}<p class="error" role="alert">{error}</p>{/if}
{#if loadError}<LoadError error={loadError} onRetry={load} />{:else if !people}<Spinner />{/if}

{#if invites.length}
  <section class="invites" aria-labelledby="waiting">
    <h2 id="waiting">Invites Waiting</h2>
    {#each invites as i (i.token)}
      <div class="invite">
        <div class="stack">
          <span>{i.role === 'admin' ? 'Admin' : 'Member'} invite</span>
          <span class="sub">Made by {i.by}, works {until(i.expires)}</span>
        </div>
        <div class="inline-copy"><Copy label="Invite Link" value={i.url} /></div>
        <button class="button small" type="button" disabled={busy} onclick={() => cancelInvite(i.token)}>Cancel</button>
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
      <span>Person</span><span>{t('peopleRole')}</span>
      <span>{t('peopleComputersLabel')}</span><span>{t('peopleLastActiveLabel')}</span>
      <span></span>
    </div>
    {#each people as p (p.id)}
      <a class="row" href="/people/{p.id}" onclick={(e) => { e.preventDefault(); onOpen(p.id); }}>
        <div class="person">
          <span class="avatar" aria-hidden="true">{p.name.slice(0, 1).toUpperCase()}</span>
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
  <Modal title="Invite Person" onClose={() => (inviting = false)}>
    {#snippet children()}
      {#if made}
        <p class="muted">{made.emailed ? `Sent to ${inviteEmail}. You can also send this link yourself.` : 'Send this link to them.'} They choose their own username and password.</p>
        <Copy label="Invite Link" value={made.url} />
        <p class="hint">Works once, {until(made.expires)}.</p>
      {:else}
        <fieldset>
          <legend>As</legend>
          <label class="choice" class:on={role === 'member'}>
            <input type="radio" bind:group={role} value="member">
            <span><strong>Member</strong><span class="muted">Their own computers, and any shared with them.</span></span>
          </label>
          <label class="choice" class:on={role === 'admin'}>
            <input type="radio" bind:group={role} value="admin">
            <span><strong>Admin</strong><span class="muted">Every computer and person, and the server's settings.</span></span>
          </label>
        </fieldset>
        {#if canEmail}
          <div class="field">
            <label for="invite-email">Email It To (Optional)</label>
            <input id="invite-email" type="email" bind:value={inviteEmail} autocomplete="off" placeholder="them@example.com">
          </div>
        {/if}
      {/if}
    {/snippet}
    {#snippet footer(close)}
      {#if made}
        <button class="button primary" type="button" onclick={close}>Done</button>
      {:else}
        <button class="button text" type="button" onclick={close}>Cancel</button>
        <button class="button primary" type="button" disabled={busy} onclick={makeInvite}>
          <Icon name="user-plus" size={18} />Make Invite Link</button>
      {/if}
    {/snippet}
  </Modal>
{/if}





<style>
  .head { display: flex; align-items: flex-end; justify-content: space-between; gap: 24px; margin-bottom: 24px; flex-wrap: wrap; }
  .title { display: flex; flex-direction: column; gap: 6px; }
  .error { margin-bottom: 16px; }
  .invites { display: flex; flex-direction: column; gap: 10px; margin-bottom: 24px; padding: 16px 20px;
    border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); }
  .invites h2 { font-size: 15px; }
  .invite { display: grid; grid-template-columns: 220px minmax(0, 1fr) auto; gap: 16px; align-items: end; }
  .invite > * { min-width: 0; }
  .inline-copy :global(label) { position: absolute; width: 1px; height: 1px; overflow: hidden; clip: rect(0 0 0 0); }
  .table { border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); overflow: hidden; }
  .row { display: grid; grid-template-columns: 2.4fr 1.2fr 1fr 1fr 40px; align-items: center; gap: 16px;
    min-height: 72px; padding: 0 20px; border-bottom: 1px solid var(--border); font-size: 14px; color: inherit; text-decoration: none; }
  a.row:hover { background: var(--high); }
  a.row:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .pill { padding: 3px 10px; border-radius: 999px; background: var(--high); color: var(--text-2); font-size: 13px; font-weight: 600; }
  .pill.admin { background: var(--accent-muted); color: var(--accent); }
  .go { display: flex; justify-content: flex-end; color: var(--text-3); }
  .row:last-child { border-bottom: 0; }
  .row.header { min-height: 44px; font-size: 12px; font-weight: 600; color: var(--text-3); }
  .person { display: flex; align-items: center; gap: 14px; min-width: 0; }
  .avatar { width: 38px; height: 38px; border-radius: 50%; background: var(--high); display: flex; align-items: center;
    justify-content: center; font-weight: 600; color: var(--accent); flex-shrink: 0; }
  .stack { display: flex; flex-direction: column; gap: 3px; min-width: 0; }
  .name { font-size: 15px; font-weight: 600; display: flex; align-items: center; gap: 6px 8px; flex-wrap: wrap; }
  .sub { font-size: 13px; color: var(--text-2); }
  .button.small { height: 38px; padding: 0 14px; font-size: 14px; border-radius: var(--r-sm); }
  fieldset { display: flex; flex-direction: column; gap: 8px; margin: 0; padding: 0; border: 0; }
  legend { margin-bottom: 8px; font-size: 13px; font-weight: 600; }
  .choice { position: relative; display: flex; padding: 12px 14px; border-radius: var(--r-md); border: 1px solid var(--border-strong);
    background: var(--surface); cursor: pointer; }
  .choice input { position: absolute; opacity: 0; pointer-events: none; }
  .choice > span { display: flex; flex-direction: column; gap: 2px; font-size: 14px; }
  .choice.on { border-color: var(--accent); background: var(--accent-muted); }
  .choice:has(input:focus-visible) { outline: 2px solid var(--accent); outline-offset: 2px; }
  .hint { font-size: 13px; color: var(--text-3); }

  @media (max-width: 900px) {
    .row.header { display: none; }
    .row { grid-template-columns: 1fr auto; padding: 14px 16px; gap: 10px 12px; }
    .row > :nth-child(3), .row > :nth-child(4) { display: none; }
    .row > :nth-child(2) { grid-column: 1; }
    .go { grid-row: 1 / span 2; grid-column: 2; }
    .invite { grid-template-columns: minmax(0, 1fr); }
  }
</style>
