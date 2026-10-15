<!-- The server's settings (admins): its name, and how it's set up, which
     its environment decides and this shows. -->
<script>
  import { t } from '../lib/i18n.js';
  import { api } from '../lib/api.js';
  import { server } from '../lib/server.svelte.js';
  import SsoCard from '../lib/SsoCard.svelte';
  import EmailSettings from '../lib/EmailSettings.svelte';
  import AlertSettings from '../lib/AlertSettings.svelte';
  import BackupSettings from '../lib/BackupSettings.svelte';
  import ServerLog from '../lib/ServerLog.svelte';
  import ServerOverview from '../lib/ServerOverview.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import { toast } from '../lib/toast.svelte.js';

  let { onGo } = $props();

  let info = $state(null);
  // More tabs past the right edge (a phone): the edge fades, so it's
  // plain there's more to scroll to.
  let tabsEl = $state(null);
  let moreTabs = $state(false);
  const measureTabs = () => { if (tabsEl) moreTabs = tabsEl.scrollWidth - tabsEl.clientWidth - tabsEl.scrollLeft > 4; };
  $effect(() => {
    measureTabs();
    addEventListener('resize', measureTabs);
    return () => removeEventListener('resize', measureTabs);
  });
  let name = $state('');
  let error = $state('');
  let loadError = $state('');
  let busy = $state(false);
  let policy = $state('standard');
  let pictures = $state(true);
  let blockInput = $state(true);
  let terminal = $state(false);

  // The page is a few short tabs rather than one long stack; the choice is
  // in the address, so a link or a reload comes back to it.
  const tabs = [
    { key: 'overview', label: t('serverSectionOverview') },
    { key: 'general', label: t('serverSectionGeneral') },
    { key: 'sign-in', label: t('serverSectionSignIn') },
    { key: 'notifications', label: t('serverSectionNotifications') },
    { key: 'features', label: t('serverSectionFeatures') },
    { key: 'connection', label: t('serverSectionConnection') },
    { key: 'backups', label: t('manageBackups') },
    { key: 'diagnostics', label: t('serverSectionDiagnostics') },
  ];
  const fromHash = () => tabs.find((t) => `#${t.key}` === location.hash)?.key ?? 'overview';
  let tab = $state(fromHash());
  $effect(() => {
    const changed = () => (tab = fromHash());
    addEventListener('hashchange', changed);
    return () => removeEventListener('hashchange', changed);
  });
  function choose(key) {
    tab = key;
    history.replaceState(null, '', key === 'overview' ? location.pathname : `#${key}`);
  }

  // Left and Right (Home and End) move between the tabs, as a tab list's do;
  // the picked one follows focus.
  function tabKey(e) {
    const step = { ArrowRight: 1, ArrowLeft: -1 }[e.key];
    const at = tabs.findIndex((x) => x.key === tab);
    const to = step ? (at + step + tabs.length) % tabs.length : e.key === 'Home' ? 0 : e.key === 'End' ? tabs.length - 1 : -1;
    if (to < 0) return;
    e.preventDefault();
    choose(tabs[to].key);
    requestAnimationFrame(() => {
      const el = tabsEl?.querySelector(`#tab-${tabs[to].key}`);
      el?.focus();
      el?.scrollIntoView({ block: 'nearest', inline: 'nearest' });
    });
  }

  function load() {
    loadError = '';
    return api('GET', '/settings')
      .then((s) => {
        info = s;
        name = s.name ?? '';
        policy = s.password_policy;
        pictures = s.computer_pictures !== false;
        blockInput = s.block_input !== false;
        terminal = s.web_terminal === true;
      })
      .catch((e) => (loadError = e.message));
  }
  $effect(() => { load(); });

  async function save(e) {
    e.preventDefault();
    busy = true;
    error = '';
    try {
      await api('PUT', '/settings', { name });
      info.name = name.trim() || null;
      server.name = info.name;
      toast(t('manageSaved'));
    } catch (err) {
      error = err.message;
    }
    busy = false;
  }

  async function savePolicy(value) {
    error = '';
    try {
      await api('PUT', '/settings', { password_policy: value });
      info.password_policy = value;
      server.strongPasswords = value === 'strong';
      toast(t('manageSaved'));
    } catch (err) {
      error = err.message;
      policy = info.password_policy;
    }
  }

  async function saveBlockInput() {
    error = '';
    try {
      await api('PUT', '/settings', { block_input: blockInput });
      info.block_input = blockInput;
      toast(t('manageSaved'));
    } catch (err) {
      error = err.message;
      blockInput = info.block_input !== false;
    }
  }

  async function savePictures() {
    error = '';
    try {
      await api('PUT', '/settings', { computer_pictures: pictures });
      info.computer_pictures = pictures;
      toast(t('manageSaved'));
    } catch (err) {
      error = err.message;
      pictures = info.computer_pictures !== false;
    }
  }

  async function saveTerminal() {
    error = '';
    try {
      await api('PUT', '/settings', { web_terminal: terminal });
      info.web_terminal = terminal;
      toast(t('manageSaved'));
    } catch (err) {
      error = err.message;
      terminal = info.web_terminal === true;
    }
  }

  const mb = (n) => (n > 1e9 ? `${(n / 1e9).toFixed(1)} GB` : `${(n / 1e6).toFixed(1)} MB`);
  const relayHost = $derived.by(() => {
    if (!info?.relay) return '';
    if (info.relay.address) return info.relay.address;
    try {
      return t('adminAboutRelayAt', { address: new URL(info.address).hostname, port: info.relay.port });
    } catch {
      return t('serverRelayPort', { port: info.relay.port });
    }
  });
</script>

<div class="head">
  <h1>{t('manageServerSettings')}</h1>
  <p class="muted">{t('serverIntro')}</p>
</div>

<div class="tabs" class:more={moreTabs} role="tablist" aria-label={t('manageServerSettings')} bind:this={tabsEl} onscroll={measureTabs} onkeydown={tabKey}>
  {#each tabs as tb (tb.key)}
    <button type="button" role="tab" class="tab" id="tab-{tb.key}" aria-controls="tab-panel" class:on={tab === tb.key} aria-selected={tab === tb.key}
      tabindex={tab === tb.key ? 0 : -1} onclick={() => choose(tb.key)}>{tb.label}</button>
  {/each}
</div>

{#if error}<p class="error" role="alert">{error}</p>{/if}

{#if info}
  <div class="cards" id="tab-panel" role="tabpanel" aria-labelledby="tab-{tab}">
    {#if tab === 'overview'}
    <ServerOverview onTab={choose} {onGo} />
    {:else if tab === 'general'}
    <form class="card panel" onsubmit={save}>
      <h2>{t('adminServerName')}</h2>
      <p class="muted">{t('adminServerNameBody')}</p>
      <div class="field">
        <label for="server-name">{t('adminServerNameLabel')}</label>
        <input id="server-name" bind:value={name} placeholder={t('adminServerNameHint')} maxlength="60" autocomplete="off">
        <span class="hint">{t('adminServerNameEmpty')}</span>
      </div>
      <div class="end">
        <button class="button primary" disabled={busy || name.trim() === (info.name ?? '')}>{t('manageSave')}</button>
      </div>
    </form>

    {:else if tab === 'sign-in'}
    <section class="card panel" aria-labelledby="security">
      <h2 id="security">{t('adminPasswords')}</h2>
      <fieldset>
        <legend>{t('adminPolicy')}</legend>
        <label class="choice" class:on={policy === 'standard'}>
          <input type="radio" bind:group={policy} value="standard" onchange={() => savePolicy('standard')}>
          <span><strong>{t('adminPolicyStandard')}</strong><span class="muted">{t('adminPolicyStandardBody')}</span></span>
        </label>
        <label class="choice" class:on={policy === 'strong'}>
          <input type="radio" bind:group={policy} value="strong" onchange={() => savePolicy('strong')}>
          <span><strong>{t('adminPolicyStrong')}</strong><span class="muted">{t('adminPolicyStrongBody')}</span></span>
        </label>
      </fieldset>
    </section>

    <SsoCard />
    {:else if tab === 'notifications'}
    <EmailSettings />
    <AlertSettings />
    {:else if tab === 'features'}
    <section class="card panel" aria-labelledby="features">
      <h2 id="features">{t('serverSectionFeatures')}</h2>
      <!-- In the app's order: Web Terminal, Computer Pictures, Block Keyboard and Mouse. -->
      <label class="switch">
        <input type="checkbox" role="switch" class="toggle" bind:checked={terminal} disabled={info.web_terminal_locked} onchange={saveTerminal}>
        <span><b>{t('adminWebTerminal')}</b><span class="muted">{t('adminWebTerminalBody')}{info.web_terminal_locked ? ` ${t('adminWebTerminalLocked')}` : ''}</span></span>
      </label>
      <label class="switch">
        <input type="checkbox" role="switch" class="toggle" bind:checked={pictures} onchange={savePictures}>
        <span><b>{t('adminPictures')}</b><span class="muted">{t('adminPicturesBody')}</span></span>
      </label>
      <label class="switch">
        <input type="checkbox" role="switch" class="toggle" bind:checked={blockInput} onchange={saveBlockInput}>
        <span><b>{t('adminBlockInput')}</b><span class="muted">{t('adminBlockInputBody')}</span></span>
      </label>
    </section>
    {:else if tab === 'backups'}
    <BackupSettings />
    {:else if tab === 'diagnostics'}
    <!-- Where the server keeps its files, for the person at its shell. -->
    <section class="card panel" aria-labelledby="files-where">
      <h2 id="files-where">{t('adminFolders')}</h2>
      <dl>
        <dt>{t('adminAboutData')}</dt><dd><span class="mono">{info.data.folder}</span><span class="hint">{mb(info.data.size)}</span></dd>
        <dt>{t('adminAboutBuilds')}</dt><dd><span class="mono">{info.agents_folder}</span></dd>
      </dl>
    </section>
    <ServerLog />
    {:else if tab === 'connection'}
    <section class="card panel" aria-labelledby="connections">
      <h2 id="connections">{t('serverSectionConnection')}</h2>
      <dl>
        <dt>{t('adminAboutAddress')}</dt>
        <dd>
          <span class="mono">{info.public_url ?? info.address}</span>
          <span class="hint">{info.public_url ? t('serverAddressSet') : t('serverAddressFromPage')}</span>
        </dd>
        <dt>{t('adminAboutRelay')}</dt>
        <dd>
          {#if info.relay}
            <span class="mono">{relayHost}</span>
            <span class="hint">
              {t('serverRelayBody', { port: info.relay.port })}
            </span>
            {#if info.relay.only}<span class="warn">{t('serverRelayOnly')}</span>{/if}
          {:else}
            <span class="warn">{t('serverRelayOffBody')}</span>
          {/if}
        </dd>
      </dl>
    </section>

    {/if}
  </div>
{:else if loadError}
  <LoadError error={loadError} onRetry={load} />
{:else}
  <Spinner />
{/if}

<style>
  .head { display: flex; flex-direction: column; gap: 6px; margin-bottom: var(--s4); }
  .tabs { display: flex; gap: var(--s1); margin-bottom: 20px; overflow-x: auto; border-bottom: 1px solid var(--border); scrollbar-width: none; }
  .tabs.more { mask-image: linear-gradient(to right, #000 calc(100% - 48px), transparent); }
  .tab { flex: none; height: 42px; padding: 0 14px; border: 0; border-bottom: 2px solid transparent; background: transparent; color: var(--text-2);
    font: inherit; font-weight: 600; font-size: var(--fs-body); cursor: pointer; white-space: nowrap; }
  .tab:hover { color: var(--text); }
  .tab.on { color: var(--accent); border-bottom-color: var(--accent); }
  .tab:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; border-radius: var(--r-sm); }
  .cards { columns: 440px 2; column-gap: 20px; max-width: 1100px; }
  /* Cards of different heights flow down their column, with no gaps between rows. */
  .cards > :global(*) { break-inside: avoid; margin-bottom: 20px; width: 100%; box-sizing: border-box; }
  .card h2 { font-size: var(--fs-name); }
  .end { display: flex; align-items: center; justify-content: flex-end; gap: 14px; }
  .hint { font-size: var(--fs-meta); color: var(--text-3); }
  dl { display: grid; grid-template-columns: 110px 1fr; gap: 14px var(--s4); margin: 0; font-size: var(--fs-body); }
  dt { color: var(--text-2); font-weight: 500; }
  dd { display: flex; flex-direction: column; gap: var(--s1); margin: 0; min-width: 0; }
  .mono { font-family: var(--mono); font-size: var(--fs-meta); overflow-wrap: anywhere; }
  .warn { font-size: var(--fs-meta); color: var(--accent); }
  fieldset { display: flex; flex-direction: column; gap: var(--s2); margin: 0; padding: 0; border: 0; }
  legend { margin-bottom: var(--s2); font-size: var(--fs-meta); font-weight: 600; }
  /* The switch on the right, as everywhere (the app's too). */
  .switch { display: flex; flex-direction: row-reverse; justify-content: space-between; gap: var(--s3); align-items: flex-start; cursor: pointer; }
  .switch + .switch { margin-top: 18px; }
  .switch .toggle { margin-top: 3px; flex: none; }
  .switch > span { display: flex; flex-direction: column; gap: 2px; font-size: var(--fs-body); }
  .choice { position: relative; display: flex; padding: var(--s3) 14px; border-radius: var(--r-md); border: 1px solid var(--border-strong);
    background: var(--raised); cursor: pointer; }
  .choice input { position: absolute; opacity: 0; pointer-events: none; }
  .choice > span { display: flex; flex-direction: column; gap: 2px; font-size: var(--fs-body); }
  .choice.on { border-color: var(--accent); background: var(--accent-muted); }
  .choice:has(input:focus-visible) { outline: 2px solid var(--accent); outline-offset: 2px; }
</style>
