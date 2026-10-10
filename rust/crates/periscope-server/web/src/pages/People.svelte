<!-- Who can sign in (admins): their roles, invites still waiting, and
     password resets. Nobody here ever sees or sets a password. -->
<script>
  import { api } from '../lib/api.js';
  import { ago, until } from '../lib/time.js';
  import Copy from '../lib/Copy.svelte';
  import Icon from '../lib/Icon.svelte';
  import Modal from '../lib/Modal.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import { toast } from '../lib/toast.svelte.js';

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
  let resetFor = $state(null);
  // Two-step verification being turned off for someone locked out.
  let unlocking = $state(null);
  let resetLink = $state(null);
  let removing = $state(null);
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

  // The last admin can't step down (the server refuses too): someone else
  // becomes one first.
  const admins = $derived((people ?? []).filter((p) => p.role === 'admin').length);
  const locked = (p) => p.role === 'admin' && admins <= 1;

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

  // Making someone an admin hands them the whole server: asked first, and
  // the menu shows their role until it's done.
  let promoting = $state(null);
  const pickRole = (p, select) => {
    if (select.value === 'admin' && p.role !== 'admin') {
      select.value = p.role;
      promoting = { ...p, select };
    } else {
      setRole(p, select.value, select);
    }
  };

  const setRole = (p, role, select) => act(async () => {
    try {
      await api('PATCH', `/people/${p.id}`, { role });
    } finally {
      // Refused (the last admin, say): the menu shows what it still is
      // (the same role again doesn't redraw it by itself).
      await load();
      if (select) select.value = people?.find((x) => x.id === p.id)?.role ?? select.value;
    }
  });

  const makeReset = (p) => act(async () => {
    resetFor = p;
    resetLink = await api('POST', `/people/${p.id}/reset`);
  });

  const turnOffTwoStep = (p, close) => act(async () => {
    await api('DELETE', `/people/${p.id}/two-step`);
    toast(`Two-step verification is off for ${p.name}.`);
    close();
    await load();
  });

  const remove = (p, close) => act(async () => {
    await api('DELETE', `/people/${p.id}`);
    toast(`${p.name} removed.`);
    close();
    await load();
  });
</script>

<div class="head">
  <div class="title">
    <h1>People</h1>
    <p class="muted">{summary}</p>
  </div>
  <button class="button primary" type="button" onclick={() => { inviting = true; made = null; role = 'member'; }}>
    <Icon name="invite" size={18} />Invite Person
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
  <div class="table" role="table" aria-label="People">
    <div class="row header" role="row">
      <span role="columnheader">Person</span><span role="columnheader">Role</span>
      <span role="columnheader">Computers</span><span role="columnheader">Last Active</span>
      <span role="columnheader"><span class="visually-hidden">Actions</span></span>
    </div>
    {#each people as p (p.id)}
      <div class="row" role="row">
        <div class="person" role="cell">
          <span class="avatar" aria-hidden="true">{p.name.slice(0, 1).toUpperCase()}</span>
          <div class="stack">
            <span class="name">{p.name}{#if p.you}<span class="tag-pill accent">You</span>{/if}{#if p.two_step}<span class="tag-pill" title="Two-Step Verification Is On"><Icon name="key" size={12} />Two-Step On</span>{/if}</span>
            <span class="sub">{p.username}</span>
          </div>
        </div>
        <div role="cell">
          <select aria-label="Role for {p.name}" value={p.role} disabled={busy || locked(p)}
            title={locked(p) ? 'The only admin. Make someone else an admin first.' : undefined}
            onchange={(e) => pickRole(p, e.currentTarget)}>
            <option value="admin">Admin</option>
            <option value="member">Member</option>
          </select>
          {#if locked(p)}<span class="only">Only Admin</span>{/if}
        </div>
        <span class="sub" role="cell">{p.computers}</span>
        <span class="sub" role="cell">{p.last_active ? ago(p.last_active) : 'Never'}</span>
        <div class="actions" role="cell">
          <button class="icon" type="button" title="Reset Password" aria-label="Reset password for {p.name}"
            disabled={busy} onclick={() => makeReset(p)}><Icon name="key" size={18} /></button>
          {#if p.two_step && !p.you}
            <button class="icon" type="button" title="Turn Off Two-Step Verification"
              aria-label="Turn off two-step verification for {p.name}" disabled={busy}
              onclick={() => (unlocking = p)}><Icon name="shield-off" size={18} /></button>
          {/if}
          {#if !p.you}
            <button class="icon danger" type="button" title="Remove" aria-label="Remove {p.name}"
              onclick={() => (removing = p)}><Icon name="trash" size={18} /></button>
          {/if}
        </div>
      </div>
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
          <Icon name="link" size={18} />Make Invite Link</button>
      {/if}
    {/snippet}
  </Modal>
{/if}

{#if resetFor && resetLink}
  <Modal title="Reset Password for {resetFor.name}" onClose={() => { resetFor = null; resetLink = null; }}>
    {#snippet children()}
      <p class="muted">
        Send this link to {resetFor.name}. They choose a new password with it, and are signed out everywhere else.
        Their password works until then.{resetLink.emailed ? ' It has gone to their email address too.' : ''}
      </p>
      <Copy label="Reset Link" value={resetLink.url} />
      <p class="hint">Works once, {until(resetLink.expires)}. A newer link replaces it.</p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button primary" type="button" onclick={close}>Done</button>
    {/snippet}
  </Modal>
{/if}

{#if promoting}
  <Modal title="Make {promoting.name} an Admin?" onClose={() => (promoting = null)}>
    {#snippet children()}
      <p class="muted">Admins manage people, every computer, deploy keys, agent updates, Activity and the server's settings.</p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>Cancel</button>
      <button class="button primary" type="button" disabled={busy} onclick={() => { setRole(promoting, 'admin', promoting.select); close(); }}>Make Admin</button>
    {/snippet}
  </Modal>
{/if}

{#if unlocking}
  <Modal title="Turn Off Two-Step Verification for {unlocking.name}?" onClose={() => (unlocking = null)}>
    {#snippet children()}
      <p class="muted">
        For someone who can't sign in: their phone lost, say, with their recovery codes. Their password alone signs
        them in again until they turn it back on.
      </p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>Cancel</button>
      <button class="button danger" type="button" disabled={busy} onclick={() => turnOffTwoStep(unlocking, close)}>Turn Off</button>
    {/snippet}
  </Modal>
{/if}

{#if removing}
  <Modal title="Remove {removing.name}?" onClose={() => (removing = null)}>
    {#snippet children()}
      <p class="muted">
        They're signed out and can't sign in again.
        {#if removing.computers}
          Their {removing.computers === 1 ? 'computer moves' : `${removing.computers} computers move`} to you, so nothing is lost.
        {/if}
      </p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>Cancel</button>
      <button class="button danger" type="button" disabled={busy} onclick={() => remove(removing, close)}>Remove</button>
    {/snippet}
  </Modal>
{/if}

<style>
  .head { display: flex; align-items: flex-end; justify-content: space-between; gap: 24px; margin-bottom: 24px; flex-wrap: wrap; }
  .title { display: flex; flex-direction: column; gap: 6px; }
  .error { margin-bottom: 16px; }
  .invites { display: flex; flex-direction: column; gap: 10px; margin-bottom: 24px; padding: 16px 20px;
    border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--surface); }
  .invites h2 { font-size: 15px; }
  .invite { display: grid; grid-template-columns: 220px minmax(0, 1fr) auto; gap: 16px; align-items: end; }
  .invite > * { min-width: 0; }
  .inline-copy :global(label) { position: absolute; width: 1px; height: 1px; overflow: hidden; clip: rect(0 0 0 0); }
  .table { border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--surface); overflow: hidden; }
  .row { display: grid; grid-template-columns: 2.4fr 1.2fr 1fr 1fr 150px; align-items: center; gap: 16px;
    min-height: 72px; padding: 0 20px; border-bottom: 1px solid var(--border); font-size: 14px; }
  .row:last-child { border-bottom: 0; }
  .row.header { min-height: 44px; font-size: 12px; font-weight: 600; letter-spacing: 0.4px; text-transform: uppercase; color: var(--text-3); }
  .person { display: flex; align-items: center; gap: 14px; min-width: 0; }
  .avatar { width: 38px; height: 38px; border-radius: 50%; background: var(--high); display: flex; align-items: center;
    justify-content: center; font-weight: 600; color: var(--accent); flex-shrink: 0; }
  .stack { display: flex; flex-direction: column; gap: 3px; min-width: 0; }
  .name { font-size: 15px; font-weight: 600; display: flex; align-items: center; gap: 6px 8px; flex-wrap: wrap; }
  .sub { font-size: 13px; color: var(--text-2); }
  .only { display: block; margin-top: 4px; font-size: 12px; color: var(--text-3); }
  select:disabled { opacity: 0.7; cursor: not-allowed; }
  select { height: 38px; padding: 0 10px; border-radius: var(--radius-sm); border: 1px solid var(--border); background: var(--field); }
  .actions { display: flex; justify-content: flex-end; gap: 4px; }
  .icon { display: inline-flex; align-items: center; justify-content: center; padding: 8px; border: 0; border-radius: var(--radius-sm); background: transparent; color: var(--text-3); cursor: pointer; }
  .icon:hover { background: var(--high); color: var(--text); }
  .icon.danger:hover { color: var(--danger); }
  .icon:focus-visible, select:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .button.small { height: 38px; padding: 0 14px; font-size: 14px; border-radius: 9px; }
  fieldset { display: flex; flex-direction: column; gap: 8px; margin: 0; padding: 0; border: 0; }
  legend { margin-bottom: 8px; font-size: 13px; font-weight: 600; }
  .choice { position: relative; display: flex; padding: 12px 14px; border-radius: var(--radius); border: 1px solid var(--border-strong);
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
    .actions { grid-row: 1 / span 2; grid-column: 2; }
    .invite { grid-template-columns: minmax(0, 1fr); }
  }
</style>
