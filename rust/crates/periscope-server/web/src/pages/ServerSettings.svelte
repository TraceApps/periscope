<!-- The server's settings (admins): its name, and how it's set up, which
     its environment decides and this shows. -->
<script>
  import PageHead from '../lib/PageHead.svelte';
  import { t } from '../lib/i18n.js';
  import { bytes } from '../lib/health.js';
  import { api } from '../lib/api.js';
  import { server, ownBack } from '../lib/server.svelte.js';
  import SsoCard from '../lib/SsoCard.svelte';
  import EmailSettings from '../lib/EmailSettings.svelte';
  import AlertSettings from '../lib/AlertSettings.svelte';
  import BackupSettings from '../lib/BackupSettings.svelte';
  import ServerLog from '../lib/ServerLog.svelte';
  import ServerOverview from '../lib/ServerOverview.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import ChoiceCards from '../lib/ChoiceCards.svelte';
  import Modal from '../lib/Modal.svelte';
  import Icon from '../lib/Icon.svelte';
  import { healthLines } from '../lib/health.js';
  import { openRecordings } from '../lib/recordings.js';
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
  let privacyMode = $state(true);
  let runCommand = $state(true);
  let recordSessions = $state(false);
  let keepDays = $state(30);
  let mostGb = $state(10);
  let terminal = $state(false);

  // The page is a few short tabs rather than one long stack; the choice is
  // in the address, so a link or a reload comes back to it.
  const tabs = [
    { key: 'overview', label: t('serverSectionOverview'), icon: 'heartbeat' },
    { key: 'general', label: t('serverSectionGeneral'), icon: 'hard-drives', body: t('serverSectionGeneralBody') },
    { key: 'sign-in', label: t('serverSectionSignIn'), icon: 'sign-in', body: t('serverSectionSignInBody') },
    { key: 'notifications', label: t('serverSectionNotifications'), icon: 'bell-ringing', body: t('serverSectionNotificationsBody') },
    { key: 'features', label: t('serverSectionFeatures'), icon: 'puzzle-piece', body: t('serverSectionFeaturesBody') },
    { key: 'connection', label: t('serverSectionConnection'), icon: 'network', body: t('serverSectionConnectionBody') },
    { key: 'backups', label: t('manageBackups'), icon: 'archive', body: t('manageBackupsBody') },
    { key: 'diagnostics', label: t('serverSectionDiagnostics'), icon: 'stethoscope', body: t('serverSectionDiagnosticsBody') },
  ];
  // The section in the address, or none (a phone's list of them).
  const fromHash = () => tabs.find((t) => `#${t.key}` === location.hash)?.key ?? null;
  let section = $state(fromHash());
  $effect(() => {
    const changed = () => (section = fromHash());
    addEventListener('hashchange', changed);
    return () => removeEventListener('hashchange', changed);
  });
  // A wide page: tabs across the top, landing on Overview. Narrower than
  // the app's (the same width of page): a list of the sections, each a
  // page further in with a way back, as the app's.
  let width = $state(1200);
  const listed = $derived(width < 920);
  const tab = $derived(section ?? 'overview');
  function choose(key) {
    section = key;
    history.replaceState(null, '', key ? `#${key}` : location.pathname);
    if (listed) scrollTo(0, 0);
  }
  const current = $derived(tabs.find((x) => x.key === tab));
  $effect(() => {
    ownBack.on = listed && !!section;
    return () => (ownBack.on = false);
  });

  // The list's Overview line says how it's doing, as the app's.
  let health = $state(null);
  $effect(() => { api('GET', '/health').then((h) => (health = h)).catch(() => {}); });
  const needs = $derived(health ? healthLines(health).filter((l) => l.state === 'attention').length : 0);

  // A phone's rows open their editor: the name, Email, Alerts.
  let editing = $state(null);
  let email = $state(null);
  let alerts = $state(null);
  function summaries() {
    api('GET', '/email').then((e) => (email = e)).catch(() => {});
    api('GET', '/alerts').then((a) => (alerts = a)).catch(() => {});
  }
  $effect(() => { if (listed && section === 'notifications') summaries(); });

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
        privacyMode = s.privacy_mode !== false;
        runCommand = s.run_command !== false;
        recordSessions = s.record_sessions === true;
        keepDays = s.recordings?.keep_days ?? 30;
        mostGb = s.recordings?.most_gb ?? 10;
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
      editing = null;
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

  async function savePrivacyMode() {
    error = '';
    try {
      await api('PUT', '/settings', { privacy_mode: privacyMode });
      info.privacy_mode = privacyMode;
      toast(t('manageSaved'));
    } catch (err) {
      error = err.message;
      privacyMode = info.privacy_mode !== false;
    }
  }

  async function saveRunCommand() {
    error = '';
    try {
      await api('PUT', '/settings', { run_command: runCommand });
      info.run_command = runCommand;
      toast(t('manageSaved'));
    } catch (err) {
      error = err.message;
      runCommand = info.run_command !== false;
    }
  }

  async function saveRecordSessions() {
    error = '';
    try {
      await api('PUT', '/settings', { record_sessions: recordSessions });
      info.record_sessions = recordSessions;
      toast(t('manageSaved'));
    } catch (err) {
      error = err.message;
      recordSessions = info.record_sessions === true;
    }
  }

  // Keep For and Most Space: saved once changed (on leaving the box), a
  // whole number in the server's range, or put back.
  async function saveRecordingLimits() {
    const was = info.recordings ?? {};
    const days = Math.round(Number(keepDays));
    const gb = Math.round(Number(mostGb));
    if (days === was.keep_days && gb === was.most_gb) return;
    error = '';
    if (!(days >= 1 && days <= 3650) || !(gb >= 1 && gb <= 100000)) {
      keepDays = was.keep_days ?? 30;
      mostGb = was.most_gb ?? 10;
      return;
    }
    try {
      await api('PUT', '/settings', { recordings_keep_days: days, recordings_most_gb: gb });
      info.recordings = { ...was, keep_days: days, most_gb: gb };
      keepDays = days;
      mostGb = gb;
      toast(t('manageSaved'));
    } catch (err) {
      error = err.message;
      keepDays = was.keep_days ?? 30;
      mostGb = was.most_gb ?? 10;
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

<div class="server" bind:clientWidth={width}>
{#if listed && section}
  <!-- A section on a phone: a page of its own, back to the list. -->
  <PageHead back={t('manageServerSettings')} backHref={location.pathname} onBack={() => choose(null)} title={current.label} />
{:else}
  <PageHead title={t('manageServerSettings')} intro={t('serverIntro')} />
{/if}

{#if listed && !section}
  <ul class="sections" aria-label={t('manageServerSettings')}>
    {#each tabs as tb (tb.key)}
      <li><a href="#{tb.key}" onclick={(e) => { e.preventDefault(); choose(tb.key); }}>
        <Icon name={tb.icon} />
        <span class="words"><span class="name">{tb.label}{#if tb.key === 'overview' && needs > 0}<Icon name="warning" size={18} />{/if}</span>
          <span class="sub">{tb.key === 'overview' ? (health ? (needs > 0 ? t('healthNeedsYou', { count: needs }) : t('healthAllSet')) : '') : tb.body}</span></span>
        <Icon name="caret-right" />
      </a></li>
    {/each}
  </ul>
{:else if !listed}
<div class="tabs" class:more={moreTabs} role="tablist" aria-label={t('manageServerSettings')} bind:this={tabsEl} onscroll={measureTabs} onkeydown={tabKey}>
  {#each tabs as tb (tb.key)}
    <button type="button" role="tab" class="tab" id="tab-{tb.key}" aria-controls="tab-panel" class:on={tab === tb.key} aria-selected={tab === tb.key}
      tabindex={tab === tb.key ? 0 : -1} onclick={() => choose(tb.key)}>{tb.label}</button>
  {/each}
</div>
{/if}

{#if error}<p class="error" role="alert">{error}</p>{/if}

{#if info && (section || !listed)}
  <div class="cards" class:one={listed} id="tab-panel" role={listed ? null : 'tabpanel'} aria-labelledby={listed ? null : `tab-${tab}`}>
    {#if tab === 'overview'}
    <ServerOverview onTab={choose} {onGo} />
    {:else if tab === 'general' && listed}
    <!-- A phone: a row that opens the field. -->
    <ul class="sections">
      <li><button type="button" onclick={() => { name = info.name ?? ''; editing = 'name'; }}>
        <Icon name="identification-badge" />
        <span class="words"><span class="name">{t('adminServerName')}</span></span>
        <span class="value">{info.name ?? 'Periscope'}</span>
        <Icon name="caret-right" />
      </button></li>
    </ul>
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
      <!-- Each policy with what it asks for, both in view, as the app's. -->
      <ChoiceCards legend={t('adminPolicy')} value={policy} onchange={(v) => { policy = v; savePolicy(v); }}
        options={[{ value: 'standard', title: t('adminPolicyStandard'), body: t('adminPolicyStandardBody') },
          { value: 'strong', title: t('adminPolicyStrong'), body: t('adminPolicyStrongBody') }]} />
    </section>

    <SsoCard />
    {:else if tab === 'notifications' && listed}
    <!-- A phone: a row each, that opens its form. -->
    <section class="group" aria-labelledby="email-row">
      <h2 id="email-row" class="group-head">{t('adminEmail')}</h2>
      <ul class="sections">
        <li><button type="button" onclick={() => (editing = 'email')}>
          <Icon name="envelope-simple" />
          <span class="words"><span class="name">{t('adminEmail')}</span>
            <span class="sub">{email ? (email.enabled ? t('adminEmailOn', { from: email.from }) : t('adminEmailOff')) : ''}</span></span>
          <Icon name="caret-right" />
        </button></li>
      </ul>
      <p class="foot">{email?.locked ? t('adminEmailLocked') : t('adminEmailBody')}</p>
    </section>
    <section class="group" aria-labelledby="alerts-row">
      <h2 id="alerts-row" class="group-head">{t('adminAlerts')}</h2>
      <ul class="sections">
        <li><button type="button" onclick={() => (editing = 'alerts')}>
          <Icon name="bell-ringing" />
          <span class="words"><span class="name">{t('adminAlerts')}</span>
            <span class="sub">{alerts ? (alerts.webhook_set ? alerts.webhook_hint : alerts.email ? t('adminAlertsEmail') : t('adminAlertsWebhookNone')) : ''}</span></span>
          <Icon name="caret-right" />
        </button></li>
      </ul>
      <p class="foot">{alerts?.locked ? t('adminAlertsLocked') : t('adminAlertsBody')}</p>
    </section>
    {:else if tab === 'notifications'}
    <EmailSettings />
    <AlertSettings />
    {:else if tab === 'features'}
    <section class="card panel" aria-labelledby="features">
      <h2 id="features">{t('serverSectionFeatures')}</h2>
      <!-- In the app's order: Web Terminal, Computer Pictures, Block Keyboard and Mouse, Privacy Mode, Run Command, Record Sessions. -->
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
      <label class="switch">
        <input type="checkbox" role="switch" class="toggle" bind:checked={privacyMode} onchange={savePrivacyMode}>
        <span><b>{t('adminPrivacyMode')}</b><span class="muted">{t('adminPrivacyModeBody')}</span></span>
      </label>
      <label class="switch">
        <input type="checkbox" role="switch" class="toggle" bind:checked={runCommand} onchange={saveRunCommand}>
        <span><b>{t('adminRunCommand')}</b><span class="muted">{t('adminRunCommandBody')}</span></span>
      </label>
      <label class="switch">
        <input type="checkbox" role="switch" class="toggle" bind:checked={recordSessions} onchange={saveRecordSessions}>
        <span><b>{t('adminRecordSessions')}</b><span class="muted">{t('adminRecordSessionsBody')}</span></span>
      </label>
      {#if recordSessions}
        <div class="recordings">
          <div class="limits">
            <div class="field">
              <label for="rec-days">{t('adminRecordingsKeepFor')}</label>
              <span class="unit"><input id="rec-days" type="number" min="1" max="3650" step="1" bind:value={keepDays} onchange={saveRecordingLimits} aria-describedby="rec-limits"><span>{t('adminRecordingsDays')}</span></span>
            </div>
            <div class="field">
              <label for="rec-gb">{t('adminRecordingsMostSpace')}</label>
              <span class="unit"><input id="rec-gb" type="number" min="1" max="100000" step="1" bind:value={mostGb} onchange={saveRecordingLimits} aria-describedby="rec-limits"><span>{t('adminRecordingsGb')}</span></span>
            </div>
          </div>
          <p class="muted small" id="rec-limits">{t('adminRecordingsLimitsBody')}</p>
          {#if info.recordings?.folder}
            <p class="muted small">{t('adminRecordingsUsed', { used: bytes(info.recordings.used ?? 0), most: bytes((info.recordings.most_gb ?? mostGb) * 2 ** 30), folder: info.recordings.folder ?? '' })}</p>
          {/if}
          <div><button class="button small" type="button" onclick={() => openRecordings(null, '/server')}><Icon name="video-camera" size={16} />{t('recordingsTitle')}</button></div>
        </div>
      {/if}
    </section>
    {:else if tab === 'backups'}
    <BackupSettings />
    {:else if tab === 'diagnostics'}
    <!-- Where the server keeps its files, for the person at its shell. -->
    <section class="card panel" aria-labelledby="files-where">
      <h2 id="files-where">{t('adminFolders')}</h2>
      <dl>
        <dt>{t('adminAboutData')}</dt><dd><span class="mono">{info.data.folder}</span><span class="hint">{bytes(info.data.size)}</span></dd>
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
{:else if !info}
  <Spinner />
{/if}
</div>

{#if editing === 'name'}
  <Modal title={t('adminServerName')} onClose={() => (editing = null)}>
    {#snippet children()}
      <form id="name-form" class="sheet" onsubmit={save}>
        <p class="muted">{t('adminServerNameBody')}</p>
        <div class="field">
          <label for="server-name">{t('adminServerNameLabel')}</label>
          <!-- svelte-ignore a11y_autofocus -->
          <input id="server-name" bind:value={name} placeholder={t('adminServerNameHint')} maxlength="60" autocomplete="off" autofocus>
          <span class="hint">{t('adminServerNameEmpty')}</span>
        </div>
      </form>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button primary" form="name-form" disabled={busy || name.trim() === (info.name ?? '')}>{t('manageSave')}</button>
    {/snippet}
  </Modal>
{:else if editing === 'email'}
  <Modal title={t('adminEmail')} phoneFull onClose={() => { editing = null; summaries(); }}>
    {#snippet children()}<EmailSettings bare onSaved={() => { editing = null; summaries(); }} />{/snippet}
  </Modal>
{:else if editing === 'alerts'}
  <Modal title={t('adminAlerts')} phoneFull onClose={() => { editing = null; summaries(); }}>
    {#snippet children()}<AlertSettings bare onSaved={() => { editing = null; summaries(); }} />{/snippet}
  </Modal>
{/if}

<style>
  .tabs { display: flex; gap: var(--s1); margin-bottom: 20px; overflow-x: auto; border-bottom: 1px solid var(--border); scrollbar-width: none; }
  .tabs.more { mask-image: linear-gradient(to right, #000 calc(100% - 48px), transparent); }
  .tab { flex: none; height: 42px; padding: 0 14px; border: 0; border-bottom: 2px solid transparent; background: transparent; color: var(--text-2);
    font: inherit; font-weight: 600; font-size: var(--fs-body); cursor: pointer; white-space: nowrap; }
  .tab:hover { color: var(--text); }
  .tab.on { color: var(--accent); border-bottom-color: var(--accent); }
  .tab:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; border-radius: var(--r-sm); }
  .cards { columns: 440px 2; column-gap: 20px; max-width: 1100px; }
  .cards.one { columns: auto; max-width: 720px; }
  /* A phone's list of sections (and a section's rows), as the app's. */
  .sections { list-style: none; margin: 0 0 20px; padding: 0; border: 1px solid var(--border); border-radius: var(--r-md);
    background: var(--surface); overflow: hidden; }
  .group .sections { margin-bottom: var(--s2); }
  .sections li + li { border-top: 1px solid var(--border); }
  .sections a, .sections button { width: 100%; display: flex; align-items: center; gap: 14px; min-height: 56px; padding: 10px var(--s4); border: 0;
    background: none; color: var(--text); font: inherit; text-decoration: none; text-align: left; cursor: pointer; box-sizing: border-box; }
  .sections a:hover, .sections button:hover { background: var(--raised); }
  .sections :global(svg) { flex: none; color: var(--text-2); }
  .words { flex: 1; display: flex; flex-direction: column; gap: 2px; min-width: 0; }
  .name { display: inline-flex; align-items: center; gap: var(--s2); font-size: var(--fs-body); font-weight: 500; }
  .name :global(svg) { color: var(--accent); }
  .sub { font-size: var(--fs-meta); color: var(--text-2); overflow-wrap: anywhere; }
  .value { font-size: var(--fs-body); color: var(--text-2); }
  .group-head { margin: 0 var(--s1) var(--s2); font-size: var(--fs-meta); font-weight: 600; color: var(--text-2); }
  .foot { margin: 0 var(--s1) 20px; font-size: var(--fs-meta); color: var(--text-3); }
  .sheet { display: flex; flex-direction: column; gap: var(--s4); }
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
  /* The switch on the right, as everywhere (the app's too). */
  .switch { display: flex; flex-direction: row-reverse; justify-content: space-between; gap: var(--s3); align-items: flex-start; cursor: pointer; }
  .switch + .switch { margin-top: 18px; }
  .switch .toggle { margin-top: 3px; flex: none; }
  .switch > span { display: flex; flex-direction: column; gap: 2px; font-size: var(--fs-body); }
  /* Record Sessions' limits, under its switch. */
  .recordings { display: flex; flex-direction: column; gap: var(--s2); margin-top: var(--s3); }
  .limits { display: flex; gap: var(--s4); flex-wrap: wrap; }
  .limits .field { width: 180px; }
  .unit { display: flex; align-items: center; gap: var(--s2); }
  .unit input { flex: 1; min-width: 0; }
  .unit > span { font-size: var(--fs-body); color: var(--text-2); }
  .small { margin: 0; font-size: var(--fs-meta); }
</style>
