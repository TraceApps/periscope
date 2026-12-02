<!-- Deploying (admins): deploy keys that add many computers from one
     command, and every computer's agent kept on this server's build. -->
<script>
  import Select from '../lib/Select.svelte';
  import { t } from '../lib/i18n.js';
  import { bytes } from '../lib/health.js';
  import { api } from '../lib/api.js';
  import { until } from '../lib/time.js';
  import InstallCommand from '../lib/InstallCommand.svelte';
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

  // Only the online ones are told to update (the server can't reach the
  // rest), so only they are counted on the button, as in the app.
  const behind = $derived((data?.devices ?? []).filter((d) => d.state === 'behind' && d.online));
  // Up to date only when every one is on this server's build, as the app
  // says it: one with no build here to compare (or not known yet) isn't.
  const allCurrent = $derived(!!data?.devices?.length && data.devices.every((d) => d.state === 'current'));
  const current = $derived((data?.devices ?? []).filter((d) => d.state === 'current').length);
  const keys = $derived((data?.keys ?? []).filter((k) => showRevoked || !k.revoked));
  const revokedCount = $derived((data?.keys ?? []).filter((k) => k.revoked).length);

  const short = (sha) => sha?.slice(0, 8);
  const date = (at) => new Date(at * 1000).toLocaleDateString([], { month: 'short', day: 'numeric', year: 'numeric' });
  // A sentence with a value set apart inside it (in code): the words before
  // and after it, so the sentence stays one string.
  const MARK = '\u0001';
  const cut = (text) => text.split(MARK);

  async function update(ids) {
    busy = true;
    error = '';
    try {
      const r = await api('POST', '/deploy/update', ids ? { devices: ids } : {});
      toast(t('deployUpdateSent', { count: r.sent ?? 0 }), { ms: 6000 });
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

  // Turning a key off asks first, as the app's Deploy does.
  let revoking = $state(null);
  async function revoke(k, close) {
    close?.();
    busy = true;
    try {
      await api('DELETE', `/deploy/keys/${k.token}`);
      toast(t('deployKeyRevoked', { name: k.name }));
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
    current: t('agentCurrent'),
    behind: t('agentBehind'),
    // It hasn't said which build it runs: not connected since joining, or
    // an agent from before builds were reported.
    unknown: t('agentUnknown'),
    'no-build': t('agentNoBuild'),
  };

  /** After the state, what's worth knowing: when an update happens. */
  const note = (d) => {
    if (!d.online) return t('deployNoteOffline');
    if (d.state === 'behind' && d.in_use) return t('deployNoteAfterSession');
    return '';
  };
</script>

<div class="head">
  <h1>{t('manageDeploy')}</h1>
  <p class="muted">{t('deployIntro')}</p>
</div>

{#if error}<p class="error" role="alert">{error}</p>{/if}
{#if loadError}<LoadError error={loadError} onRetry={load} />{:else if !data}<Spinner />{/if}

{#if data}
  <section aria-labelledby="agents">
    <div class="section-head">
      <div>
        <h2 id="agents">{t('deployUpdates')}</h2>
        <p class="muted">
          {t('deployOnBuild', { current, count: data.devices.length })}
        </p>
      </div>
      <!-- Nothing behind: says so, as the app's row does, beside the button. -->
      {#if allCurrent}<span class="muted small">{t('deployUpdateNone')}</span>{/if}
      <button class="button primary" type="button" disabled={busy || !behind.length} onclick={() => update(null)}>
        <Icon name="arrow-circle-up" size={18} />{t('deployUpdateAll', { count: behind.length })}
      </button>
    </div>

    <div class="builds">
      {#each data.builds as b (b.arch)}
        <div class="build">
          <span class="arch">{b.label ?? b.arch}</span>
          {#if b.sha256}
            <span class="sub">{t('deployBuildHash', { sha: short(b.sha256) })} · {t('deployBuildInfo', { size: bytes(b.size), when: date(b.modified) })}</span>
          {:else}
            {@const [before, after] = cut(t('deployNoBuildPut', { file: MARK }))}
            <span class="sub">{before}<code>{b.file}</code>{after}</span>
          {/if}
        </div>
      {/each}
    </div>

    {#if data.devices.length}
      <div class="table" role="table" aria-label={t('healthAgents')}>
        {#each data.devices as d (d.id)}
          <div class="row" role="row">
            <div class="device" role="cell">
              <OsBadge id={d.os} size={34} />
              <div class="stack">
                <span class="name">{d.name}</span>
                <span class="sub">{t('deployComputerInfo', { label: d.label || d.arch || '?', version: d.version ?? '?' })}</span>
              </div>
            </div>
            <div class="state {d.state}" role="cell">
              <span>{stateLabel[d.state]}</span>{#if note(d)}<span class="sub">{note(d)}</span>{/if}
            </div>
            <div class="actions" role="cell">
              {#if d.state === 'behind'}
                <button class="button small" type="button" disabled={busy || !d.online} onclick={() => update([d.id])}>{t('deployUpdateOne')}</button>
              {/if}
            </div>
          </div>
        {/each}
      </div>
    {:else}
      <!-- None yet, as the app's row says it. -->
      <Empty compact icon="monitor" title={t('computersNone')} />
    {/if}
  </section>

  <section aria-labelledby="keys">
    <div class="section-head">
      <div>
        <h2 id="keys">{t('deployKeys')}</h2>
        <p class="muted">{t('deployKeysBody')}</p>
      </div>
      <button class="button" type="button" onclick={openMaking}><Icon name="plus" size={18} />{t('deployKeyNew')}</button>
    </div>

    {#if keys.length}
      <div class="keys">
        {#each keys as k (k.token)}
          <div class="key" class:revoked={k.revoked}>
            <div class="key-head">
              <div class="stack">
                <span class="name">{k.name}</span>
                <span class="sub">
                  {k.group} · {k.access === 'ask' ? t('deviceAccessAsk') : t('deviceAccessNow')} ·
                  {k.max_uses ? t('deployKeyUsesOf', { uses: k.uses, max: k.max_uses }) : t('deployKeyUses', { uses: k.uses })} ·
                  {k.revoked ? t('deployKeyOff') : k.expires ? (k.expires > Date.now() / 1000 ? t('deployKeyExpires', { when: until(k.expires) }) : t('deployKeyRanOut')) : t('deployKeyNoEnd')}
                </span>
              </div>
              {#if !k.revoked}
                <button class="button small" type="button" disabled={busy} onclick={() => (revoking = k)}>{t('deployKeyRevoke')}</button>
              {/if}
            </div>
            {#if !k.revoked}<InstallCommand url={k.url} />{/if}
          </div>
        {/each}
      </div>
    {:else}
      <Empty compact icon="barcode" title={t('deployKeysNoneTitle')}>
        {t('deployKeysNoneBody')}
      </Empty>
    {/if}
    {#if revokedCount}
      <button class="link" type="button" onclick={() => (showRevoked = !showRevoked)}>
        {showRevoked ? t('deployKeysHideOff', { count: revokedCount }) : t('deployKeysShowOff', { count: revokedCount })}
      </button>
    {/if}
  </section>
{/if}

{#if making}
  <Modal title={made ? t('deployKeyReady') : t('deployKeyNew')} onClose={() => (making = false)}>
    {#snippet children()}
      {#if made}
        <p class="muted">{t('deployKeyRunBody')}</p>
        <InstallCommand url={made.url} />
        <Copy label={t('deployKeyLink')} value={made.url} />
      {:else}
        <div class="field">
          <label for="key-name">{t('deployKeyName')}</label>
          <input id="key-name" bind:value={keyName} placeholder={t('deployKeyNameHint')} maxlength="60" autocomplete="off">
        </div>
        <div class="field">
          <label for="key-group">{t('deployKeyGroup')}</label>
          <input id="key-group" bind:value={keyGroup} maxlength="60" autocomplete="off">
        </div>
        <fieldset>
          <legend>{t('addComputerWhenConnects')}</legend>
          <label class="choice" class:on={keyAccess === 'unattended'}>
            <input type="radio" bind:group={keyAccess} value="unattended">
            <span><strong>{t('deviceAccessNow')}</strong><span class="muted">{t('deviceAccessNowBody')}</span></span>
          </label>
          <label class="choice" class:on={keyAccess === 'ask'}>
            <input type="radio" bind:group={keyAccess} value="ask">
            <span><strong>{t('deviceAccessAsk')}</strong><span class="muted">{t('deviceAccessAskBody')}</span></span>
          </label>
        </fieldset>
        <div class="pair">
          <div class="field">
            <label for="key-limit">{t('deployKeyMaxUses')}</label>
            <input id="key-limit" type="number" min="1" bind:value={keyLimit} placeholder={t('shareLinkAnyNumber')}>
          </div>
          <div class="field">
            <label for="key-days">{t('deployKeyWorksFor')}</label>
            <Select id="key-days" value={keyDays} onchange={(v) => (keyDays = v)}
              options={[{ value: '1', label: t('deployKeyDaysOption', { count: 1 }) }, { value: '7', label: t('deployKeyDaysOption', { count: 7 }) }, { value: '30', label: t('deployKeyDaysOption', { count: 30 }) }, { value: '', label: t('deployKeyUntilOff') }]} />
          </div>
        </div>
      {/if}
    {/snippet}
    {#snippet footer(close)}
      {#if made}
        <button class="button primary" type="button" onclick={close}>{t('manageDone')}</button>
      {:else}
        <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
        <button class="button primary" type="button" disabled={busy || !keyName.trim()} onclick={makeKey}>{t('deployKeyMake')}</button>
      {/if}
    {/snippet}
  </Modal>
{/if}


{#if revoking}
  <Modal title={t('deployKeyRevokeTitle', { name: revoking.name })} onClose={() => (revoking = null)}>
    {#snippet children()}<p>{t('deployKeyRevokeBody')}</p>{/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button danger" type="button" disabled={busy} onclick={() => revoke(revoking, close)}>{t('deployKeyRevoke')}</button>
    {/snippet}
  </Modal>
{/if}
<style>
  .head { display: flex; flex-direction: column; gap: 6px; margin-bottom: 28px; }
  section { margin-bottom: 40px; }
  .section-head { display: flex; align-items: flex-end; justify-content: space-between; gap: var(--s4); margin-bottom: var(--s4); flex-wrap: wrap; }
  .section-head h2 { margin-bottom: var(--s1); }
  .error { margin-bottom: var(--s4); }
  .builds { display: grid; grid-template-columns: repeat(auto-fit, minmax(260px, 1fr)); gap: var(--s3); margin-bottom: var(--s4); }
  .build { display: flex; flex-direction: column; gap: 3px; padding: var(--s3) var(--s4); border-radius: var(--r-md); border: 1px solid var(--border);
    background: var(--surface); min-width: 260px; }
  .arch { font-weight: 600; font-size: var(--fs-body); }
  code { font-family: var(--mono); font-size: var(--fs-meta); }
  .table { border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); overflow: hidden; }
  .row { display: grid; grid-template-columns: 2fr 1.5fr 120px; align-items: center; gap: var(--s4); min-height: 64px; padding: 0 20px;
    border-bottom: 1px solid var(--border); font-size: var(--fs-body); }
  .row:last-child { border-bottom: 0; }
  .device { display: flex; align-items: center; gap: var(--s3); min-width: 0; }
  .stack { display: flex; flex-direction: column; gap: 3px; min-width: 0; }
  .name { font-weight: 600; }
  .sub { font-size: var(--fs-meta); color: var(--text-2); font-weight: 400; }
  .state { font-weight: 500; }
  .state.current { color: var(--online); }
  .state.behind { color: var(--accent); }
  .state.unknown, .state.no-build { color: var(--text-2); }
  .actions { display: flex; justify-content: flex-end; }
  .button.small { height: 36px; padding: 0 14px; font-size: var(--fs-body); border-radius: var(--r-sm); }
  .keys { display: flex; flex-direction: column; gap: var(--s3); }
  .key { display: flex; flex-direction: column; gap: 14px; padding: 18px 20px; border-radius: var(--r-md); border: 1px solid var(--border);
    background: var(--surface); }
  .key.revoked { opacity: 0.6; }
  .key-head { display: flex; align-items: flex-start; justify-content: space-between; gap: var(--s4); }
  .link { margin-top: var(--s3); padding: 0; border: 0; background: none; color: var(--accent); font-size: var(--fs-body); cursor: pointer; }
  fieldset { display: flex; flex-direction: column; gap: var(--s2); margin: 0; padding: 0; border: 0; }
  legend { margin-bottom: var(--s2); font-size: var(--fs-meta); font-weight: 600; }
  .choice { position: relative; display: flex; padding: var(--s3) 14px; border-radius: var(--r-md); border: 1px solid var(--border-strong);
    background: var(--surface); cursor: pointer; }
  .choice input { position: absolute; opacity: 0; pointer-events: none; }
  .choice > span { display: flex; flex-direction: column; gap: 2px; font-size: var(--fs-body); }
  .choice.on { border-color: var(--accent); background: var(--accent-muted); }
  .choice:has(input:focus-visible) { outline: 2px solid var(--accent); outline-offset: 2px; }
  .pair { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: var(--s3); }

  @media (max-width: 700px) {
    .row { grid-template-columns: 1fr auto; padding: var(--s3) var(--s4); }
    .state { grid-column: 1; }
    .actions { grid-row: 1 / span 2; grid-column: 2; }
    .pair { grid-template-columns: 1fr; }
  }
</style>
