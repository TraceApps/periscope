<!-- Deploying (admins): deploy keys that add many computers from one
     command, and every computer's agent kept on this server's build. -->
<script>
  import { api } from '../lib/api.js';
  import { until } from '../lib/time.js';
  import Copy from '../lib/Copy.svelte';
  import Icon from '../lib/Icon.svelte';
  import Modal from '../lib/Modal.svelte';
  import OsBadge from '../lib/OsBadge.svelte';
  import Empty from '../lib/Empty.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import { toast } from '../lib/toast.svelte.js';

  let data = $state(null);
  let error = $state('');
  let loadError = $state('');
  let busy = $state(false);

  // A new deploy key being made, and the one just made.
  let making = $state(false);
  let keyName = $state('');
  let keyGroup = $state('Home');
  let keyAccess = $state('unattended');
  let keyLimit = $state('');
  let keyDays = $state('30');
  let made = $state(null);
  let showRevoked = $state(false);

  async function load() {
    try {
      data = await api('GET', '/deploy');
      loadError = '';
    } catch (e) {
      loadError = e.message;
    }
  }

  // Kept fresh while it's up, so an update is seen landing.
  $effect(() => {
    load();
    const every = setInterval(() => {
      if (!document.hidden) load();
    }, 5000);
    return () => clearInterval(every);
  });

  const behind = $derived((data?.devices ?? []).filter((d) => d.state === 'behind'));
  const current = $derived((data?.devices ?? []).filter((d) => d.state === 'current').length);
  const keys = $derived((data?.keys ?? []).filter((k) => showRevoked || !k.revoked));
  const revokedCount = $derived((data?.keys ?? []).filter((k) => k.revoked).length);

  const mb = (n) => `${(n / 1e6).toFixed(1)} MB`;
  const short = (sha) => sha?.slice(0, 8);
  const date = (t) => new Date(t * 1000).toLocaleDateString([], { month: 'short', day: 'numeric', year: 'numeric' });

  async function update(ids) {
    busy = true;
    error = '';
    try {
      const r = await api('POST', '/deploy/update', ids ? { devices: ids } : {});
      toast(r.sent
        ? `Told ${r.sent} ${r.sent === 1 ? 'computer' : 'computers'} to update. Each does once nobody's connected to it.`
        : 'Nothing to update: those computers are offline or up to date.', { ms: 6000 });
      await load();
    } catch (e) {
      error = e.message;
    }
    busy = false;
  }

  async function makeKey() {
    busy = true;
    error = '';
    try {
      made = await api('POST', '/deploy/keys', {
        name: keyName,
        group: keyGroup,
        access: keyAccess,
        max_uses: keyLimit ? Number(keyLimit) : null,
        days: keyDays ? Number(keyDays) : null,
      });
      await load();
    } catch (e) {
      error = e.message;
    }
    busy = false;
  }

  async function revoke(k) {
    busy = true;
    try {
      await api('DELETE', `/deploy/keys/${k.token}`);
      toast(`The deploy key “${k.name}” is off.`);
      await load();
    } catch (e) {
      error = e.message;
    }
    busy = false;
  }

  function openMaking() {
    made = null;
    keyName = '';
    keyGroup = 'Home';
    keyAccess = 'unattended';
    keyLimit = '';
    keyDays = '30';
    making = true;
  }

  const stateLabel = {
    current: 'Up to date',
    behind: 'Update available',
    // It hasn't said which build it runs: not connected since joining, or
    // an agent from before builds were reported.
    unknown: 'Not known yet',
    'no-build': 'No build on this server',
  };

  /** After the state, what's worth knowing: when an update happens. */
  const note = (d) => {
    if (!d.online) return ', offline';
    if (d.state === 'behind' && d.in_use) return ', after the session';
    return '';
  };
</script>

<div class="head">
  <h1>Deploy</h1>
  <p class="muted">Add many computers at once, and keep every agent up to date.</p>
</div>

{#if error}<p class="error" role="alert">{error}</p>{/if}
{#if loadError}<LoadError error={loadError} onRetry={load} />{:else if !data}<Spinner />{/if}

{#if data}
  <section aria-labelledby="agents">
    <div class="section-head">
      <div>
        <h2 id="agents">Agent Updates</h2>
        <p class="muted">
          {current} of {data.devices.length} {data.devices.length === 1 ? 'computer is' : 'computers are'} on this server's build.
        </p>
      </div>
      <button class="button primary" type="button" disabled={busy || !behind.length} onclick={() => update(null)}>
        <Icon name="deploy" size={18} />Update All{behind.length ? ` (${behind.length})` : ''}
      </button>
    </div>

    <div class="builds">
      {#each data.builds as b (b.arch)}
        <div class="build">
          <span class="arch">{b.label ?? b.arch}</span>
          {#if b.sha256}
            <span class="sub">Build {short(b.sha256)} · {mb(b.size)} · {date(b.modified)}</span>
          {:else}
            <span class="sub">None on this server. Put <code>{b.file}</code> in its agents folder.</span>
          {/if}
        </div>
      {/each}
    </div>

    {#if data.devices.length}
      <div class="table" role="table" aria-label="Agents">
        {#each data.devices as d (d.id)}
          <div class="row" role="row">
            <div class="device" role="cell">
              <OsBadge id={d.os} size={34} />
              <div class="stack">
                <span class="name">{d.name}</span>
                <span class="sub">{d.label || d.arch || 'Unknown'}{d.build ? ` · build ${short(d.build)}` : ''}</span>
              </div>
            </div>
            <div class="state {d.state}" role="cell">
              <span>{stateLabel[d.state]}</span>{#if note(d)}<span class="sub">{note(d)}</span>{/if}
            </div>
            <div class="actions" role="cell">
              {#if d.state === 'behind'}
                <button class="button small" type="button" disabled={busy || !d.online} onclick={() => update([d.id])}>Update</button>
              {/if}
            </div>
          </div>
        {/each}
      </div>
    {/if}
  </section>

  <section aria-labelledby="keys">
    <div class="section-head">
      <div>
        <h2 id="keys">Deploy Keys</h2>
        <p class="muted">One install command for many computers: for a script, or everyone's laptops.</p>
      </div>
      <button class="button" type="button" onclick={openMaking}><Icon name="plus" size={18} />New Deploy Key</button>
    </div>

    {#if keys.length}
      <div class="keys">
        {#each keys as k (k.token)}
          <div class="key" class:revoked={k.revoked}>
            <div class="key-head">
              <div class="stack">
                <span class="name">{k.name}</span>
                <span class="sub">
                  {k.group} · {k.access === 'ask' ? 'Ask Every Time' : 'Connect Right Away'} ·
                  {k.uses}{k.max_uses ? ` of ${k.max_uses}` : ''} {k.uses === 1 && !k.max_uses ? 'computer' : 'computers'} added ·
                  {k.revoked ? 'Turned off' : k.expires ? (k.expires > Date.now() / 1000 ? `works ${until(k.expires)}` : 'Ran out') : 'No end date'}
                </span>
              </div>
              {#if !k.revoked}
                <button class="button small" type="button" disabled={busy} onclick={() => revoke(k)}>Turn Off</button>
              {/if}
            </div>
            {#if !k.revoked}
              <Copy label="Linux" value={k.command} />
              {#if k.windows_command}<Copy label="Windows (PowerShell)" value={k.windows_command} />{/if}
            {/if}
          </div>
        {/each}
      </div>
    {:else}
      <Empty compact icon="key" title="No Deploy Keys Yet">
        Make one to add many computers with a single install command.
      </Empty>
    {/if}
    {#if revokedCount}
      <button class="link" type="button" onclick={() => (showRevoked = !showRevoked)}>
        {showRevoked ? 'Hide' : 'Show'} {revokedCount} turned off
      </button>
    {/if}
  </section>
{/if}

{#if making}
  <Modal title={made ? 'Deploy Key Ready' : 'New Deploy Key'} onClose={() => (making = false)}>
    {#snippet children()}
      {#if made}
        <p class="muted">Run the one for each computer: it installs the agent and joins it here. On Linux, run it as the person who uses the computer (not as root). On Windows it installs for the whole computer, so run it as an administrator (or from a management tool, which runs it as SYSTEM).</p>
        <Copy label="Linux" value={made.command} />
        {#if made.windows_command}<Copy label="Windows (PowerShell)" value={made.windows_command} />{/if}
        <Copy label="Or Open This Link There" value={made.url} />
      {:else}
        <div class="field">
          <label for="key-name">Name</label>
          <input id="key-name" bind:value={keyName} placeholder="Office laptops" maxlength="60" autocomplete="off">
        </div>
        <div class="field">
          <label for="key-group">Group</label>
          <input id="key-group" bind:value={keyGroup} maxlength="60" autocomplete="off">
        </div>
        <fieldset>
          <legend>When Someone Connects</legend>
          <label class="choice" class:on={keyAccess === 'unattended'}>
            <input type="radio" bind:group={keyAccess} value="unattended">
            <span><strong>Connect Right Away</strong><span class="muted">No one needs to be at the computer.</span></span>
          </label>
          <label class="choice" class:on={keyAccess === 'ask'}>
            <input type="radio" bind:group={keyAccess} value="ask">
            <span><strong>Ask Every Time</strong><span class="muted">Whoever's at it lets each connection in.</span></span>
          </label>
        </fieldset>
        <div class="pair">
          <div class="field">
            <label for="key-limit">Computers</label>
            <input id="key-limit" type="number" min="1" bind:value={keyLimit} placeholder="Any number">
          </div>
          <div class="field">
            <label for="key-days">Works For</label>
            <select id="key-days" bind:value={keyDays}>
              <option value="1">1 day</option>
              <option value="7">7 days</option>
              <option value="30">30 days</option>
              <option value="">Until turned off</option>
            </select>
          </div>
        </div>
      {/if}
    {/snippet}
    {#snippet footer(close)}
      {#if made}
        <button class="button primary" type="button" onclick={close}>Done</button>
      {:else}
        <button class="button text" type="button" onclick={close}>Cancel</button>
        <button class="button primary" type="button" disabled={busy || !keyName.trim()} onclick={makeKey}>Make Deploy Key</button>
      {/if}
    {/snippet}
  </Modal>
{/if}

<style>
  .head { display: flex; flex-direction: column; gap: 6px; margin-bottom: 28px; }
  section { margin-bottom: 40px; }
  .section-head { display: flex; align-items: flex-end; justify-content: space-between; gap: 16px; margin-bottom: 16px; flex-wrap: wrap; }
  .section-head h2 { margin-bottom: 4px; }
  .error { margin-bottom: 16px; }
  .builds { display: grid; grid-template-columns: repeat(auto-fit, minmax(260px, 1fr)); gap: 12px; margin-bottom: 16px; }
  .build { display: flex; flex-direction: column; gap: 3px; padding: 12px 16px; border-radius: 12px; border: 1px solid var(--border);
    background: var(--surface); min-width: 260px; }
  .arch { font-weight: 600; font-family: var(--mono); font-size: 14px; }
  code { font-family: var(--mono); font-size: 12.5px; }
  .table { border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--surface); overflow: hidden; }
  .row { display: grid; grid-template-columns: 2fr 1.5fr 120px; align-items: center; gap: 16px; min-height: 64px; padding: 0 20px;
    border-bottom: 1px solid var(--border); font-size: 14px; }
  .row:last-child { border-bottom: 0; }
  .device { display: flex; align-items: center; gap: 12px; min-width: 0; }
  .stack { display: flex; flex-direction: column; gap: 3px; min-width: 0; }
  .name { font-weight: 600; }
  .sub { font-size: 13px; color: var(--text-2); font-weight: 400; }
  .state { font-weight: 500; }
  .state.current { color: var(--online); }
  .state.behind { color: var(--asleep); }
  .state.unknown, .state.no-build { color: var(--text-2); }
  .actions { display: flex; justify-content: flex-end; }
  .button.small { height: 36px; padding: 0 14px; font-size: 14px; border-radius: 9px; }
  .keys { display: flex; flex-direction: column; gap: 12px; }
  .key { display: flex; flex-direction: column; gap: 14px; padding: 18px 20px; border-radius: var(--radius-lg); border: 1px solid var(--border);
    background: var(--surface); }
  .key.revoked { opacity: 0.6; }
  .key-head { display: flex; align-items: flex-start; justify-content: space-between; gap: 16px; }
  .link { margin-top: 12px; padding: 0; border: 0; background: none; color: var(--accent); font-size: 14px; cursor: pointer; }
  fieldset { display: flex; flex-direction: column; gap: 8px; margin: 0; padding: 0; border: 0; }
  legend { margin-bottom: 8px; font-size: 13px; font-weight: 600; }
  .choice { position: relative; display: flex; padding: 12px 14px; border-radius: var(--radius); border: 1px solid var(--border-strong);
    background: var(--surface); cursor: pointer; }
  .choice input { position: absolute; opacity: 0; pointer-events: none; }
  .choice > span { display: flex; flex-direction: column; gap: 2px; font-size: 14px; }
  .choice.on { border-color: var(--accent); background: var(--accent-muted); }
  .choice:has(input:focus-visible) { outline: 2px solid var(--accent); outline-offset: 2px; }
  .pair { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 12px; }

  @media (max-width: 700px) {
    .row { grid-template-columns: 1fr auto; padding: 12px 16px; }
    .state { grid-column: 1; }
    .actions { grid-row: 1 / span 2; grid-column: 2; }
    .pair { grid-template-columns: 1fr; }
  }
</style>
