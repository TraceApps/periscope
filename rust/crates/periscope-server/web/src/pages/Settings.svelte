<!-- The server's settings (admins): its name, and how it's set up, which
     its environment decides and this shows. -->
<script>
  import { api } from '../lib/api.js';
  import { server } from '../lib/server.svelte.js';
  import SsoCard from '../lib/SsoCard.svelte';
  import EmailSettings from '../lib/EmailSettings.svelte';
  import AlertSettings from '../lib/AlertSettings.svelte';
  import BackupSettings from '../lib/BackupSettings.svelte';
  import ServerLog from '../lib/ServerLog.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import { toast } from '../lib/toast.svelte.js';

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
  let terminal = $state(false);

  // The page is a few short tabs rather than one long stack; the choice is
  // in the address, so a link or a reload comes back to it.
  const tabs = [
    { key: 'general', label: 'General' },
    { key: 'sign-in', label: 'Sign-In' },
    { key: 'notifications', label: 'Notifications' },
    { key: 'features', label: 'Features' },
    { key: 'connection', label: 'Connection' },
    { key: 'backups', label: 'Backups' },
    { key: 'diagnostics', label: 'Diagnostics' },
  ];
  const fromHash = () => tabs.find((t) => `#${t.key}` === location.hash)?.key ?? 'general';
  let tab = $state(fromHash());
  $effect(() => {
    const changed = () => (tab = fromHash());
    addEventListener('hashchange', changed);
    return () => removeEventListener('hashchange', changed);
  });
  function choose(key) {
    tab = key;
    history.replaceState(null, '', key === 'general' ? location.pathname : `#${key}`);
  }

  function load() {
    loadError = '';
    return api('GET', '/settings')
      .then((s) => {
        info = s;
        name = s.name ?? '';
        policy = s.password_policy;
        pictures = s.computer_pictures !== false;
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
      toast('Saved.');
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
      toast('Saved.');
    } catch (err) {
      error = err.message;
      policy = info.password_policy;
    }
  }

  async function savePictures() {
    error = '';
    try {
      await api('PUT', '/settings', { computer_pictures: pictures });
      info.computer_pictures = pictures;
      toast(pictures ? 'Computer pictures are on.' : 'Computer pictures are off.');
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
      toast(terminal ? 'The web terminal is on.' : 'The web terminal is off.');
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
      return `${new URL(info.address).hostname}, UDP port ${info.relay.port}`;
    } catch {
      return `UDP port ${info.relay.port}`;
    }
  });
</script>

<div class="head">
  <h1>Settings</h1>
  <p class="muted">This server's name, who can sign in and how, and what it can do.</p>
</div>

<div class="tabs" class:more={moreTabs} role="tablist" aria-label="Settings" bind:this={tabsEl} onscroll={measureTabs}>
  {#each tabs as t (t.key)}
    <button type="button" role="tab" class="tab" class:on={tab === t.key} aria-selected={tab === t.key} onclick={() => choose(t.key)}>{t.label}</button>
  {/each}
</div>

{#if error}<p class="error" role="alert">{error}</p>{/if}

{#if info}
  <div class="cards">
    {#if tab === 'general'}
    <form class="card" onsubmit={save}>
      <h2>Name</h2>
      <p class="muted">Shown when people sign in, on invites and install pages, and in the Periscope app.</p>
      <div class="field">
        <label for="server-name">Server Name</label>
        <input id="server-name" bind:value={name} placeholder="Home" maxlength="60" autocomplete="off">
        <span class="hint">Leave it empty to show its address instead.</span>
      </div>
      <div class="end">
        <button class="button primary" disabled={busy || name.trim() === (info.name ?? '')}>Save Name</button>
      </div>
    </form>

    <section class="card" aria-labelledby="about">
      <h2 id="about">About</h2>
      <dl>
        <dt>Version</dt><dd>{info.version}</dd>
        <dt>People</dt><dd>{info.people}</dd>
        <dt>Computers</dt><dd>{info.devices}</dd>
        <dt>Data</dt><dd><span class="mono">{info.data.folder}</span><span class="hint">{mb(info.data.size)}</span></dd>
        <dt>Agent Builds</dt><dd><span class="mono">{info.agents_folder}</span></dd>
      </dl>
    </section>
    {:else if tab === 'sign-in'}
    <section class="card" aria-labelledby="security">
      <h2 id="security">Passwords</h2>
      <fieldset>
        <legend>Password Policy</legend>
        <label class="choice" class:on={policy === 'standard'}>
          <input type="radio" bind:group={policy} value="standard" onchange={() => savePolicy('standard')}>
          <span><strong>Standard</strong><span class="muted">At least 10 characters.</span></span>
        </label>
        <label class="choice" class:on={policy === 'strong'}>
          <input type="radio" bind:group={policy} value="strong" onchange={() => savePolicy('strong')}>
          <span><strong>Strong</strong><span class="muted">At least 10 characters and hard to guess (the strength meter has to say Strong). New passwords only; the ones people have keep working.</span></span>
        </label>
      </fieldset>
    </section>

    <SsoCard />
    {:else if tab === 'notifications'}
    <EmailSettings />
    <AlertSettings />
    {:else if tab === 'features'}
    <section class="card" aria-labelledby="features">
      <h2 id="features">Features</h2>
      <label class="switch">
        <input type="checkbox" class="toggle" bind:checked={pictures} onchange={savePictures}>
        <span><b>Computer Pictures</b><span class="muted">Keep each computer's last picture, from the browser viewer and the app, and show it on the Computers page. Only people who can connect to a computer see its picture. Turning this off deletes them all.</span></span>
      </label>
      <label class="switch">
        <input type="checkbox" class="toggle" bind:checked={terminal} disabled={info.web_terminal_locked} onchange={saveTerminal}>
        <span><b>Web Terminal and Remote Desktops</b><span class="muted">Lets people open an SSH terminal, or a VNC or RDP desktop, to their saved hosts from the browser (under Computers). The server makes the connection, so it can reach anything the server can: turn it on only if everyone who signs in may do that.{info.web_terminal_locked ? ' Set by PERISCOPE_WEB_TERMINAL.' : ''}</span></span>
      </label>
    </section>
    {:else if tab === 'backups'}
    <BackupSettings />
    {:else if tab === 'diagnostics'}
    <ServerLog />
    {:else if tab === 'connection'}
    <section class="card" aria-labelledby="connections">
      <h2 id="connections">Connections</h2>
      <dl>
        <dt>Address</dt>
        <dd>
          <span class="mono">{info.public_url ?? info.address}</span>
          <span class="hint">{info.public_url ? 'Set by PERISCOPE_PUBLIC_URL.' : 'The one this page came from. Set PERISCOPE_PUBLIC_URL to fix it.'}</span>
        </dd>
        <dt>Relay</dt>
        <dd>
          {#if info.relay}
            <span class="mono">{relayHost}</span>
            <span class="hint">
              For computers and viewers that can't reach each other directly. UDP port {info.relay.port} has to be open to it.
            </span>
            {#if info.relay.only}<span class="warn">Every connection is relayed, for testing (PERISCOPE_RELAY_ONLY).</span>{/if}
          {:else}
            <span class="warn">Off. Connections only work where the two ends can reach each other directly. To turn it on, forward a UDP port to this server and set PERISCOPE_RELAY_ADDRESS.</span>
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
  .head { display: flex; flex-direction: column; gap: 6px; margin-bottom: 16px; }
  .tabs { display: flex; gap: 4px; margin-bottom: 20px; overflow-x: auto; border-bottom: 1px solid var(--border); scrollbar-width: none; }
  .tabs.more { mask-image: linear-gradient(to right, #000 calc(100% - 48px), transparent); }
  .tab { flex: none; height: 42px; padding: 0 14px; border: 0; border-bottom: 2px solid transparent; background: transparent; color: var(--text-2);
    font: inherit; font-weight: 600; font-size: 14px; cursor: pointer; white-space: nowrap; }
  .tab:hover { color: var(--text); }
  .tab.on { color: var(--accent); border-bottom-color: var(--accent); }
  .tab:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; border-radius: var(--r-sm); }
  .cards { columns: 440px 2; column-gap: 20px; max-width: 1100px; }
  /* Cards of different heights flow down their column, with no gaps between rows. */
  .cards > :global(*) { break-inside: avoid; margin-bottom: 20px; width: 100%; box-sizing: border-box; }
  .card { display: flex; flex-direction: column; gap: 16px; padding: 24px; border: 1px solid var(--border); border-radius: var(--r-md);
    background: var(--surface); }
  .card h2 { font-size: 17px; }
  .end { display: flex; align-items: center; justify-content: flex-end; gap: 14px; }
  .hint { font-size: 13px; color: var(--text-3); }
  dl { display: grid; grid-template-columns: 110px 1fr; gap: 14px 16px; margin: 0; font-size: 14px; }
  dt { color: var(--text-2); font-weight: 500; }
  dd { display: flex; flex-direction: column; gap: 4px; margin: 0; min-width: 0; }
  .mono { font-family: var(--mono); font-size: 13px; overflow-wrap: anywhere; }
  .warn { font-size: 13px; color: var(--accent); }
  fieldset { display: flex; flex-direction: column; gap: 8px; margin: 0; padding: 0; border: 0; }
  legend { margin-bottom: 8px; font-size: 13px; font-weight: 600; }
  .switch { display: flex; gap: 12px; align-items: flex-start; cursor: pointer; }
  .switch + .switch { margin-top: 18px; }
  .switch .toggle { margin-top: 3px; flex: none; }
  .switch > span { display: flex; flex-direction: column; gap: 2px; font-size: 14px; }
  .choice { position: relative; display: flex; padding: 12px 14px; border-radius: var(--r-md); border: 1px solid var(--border-strong);
    background: var(--raised); cursor: pointer; }
  .choice input { position: absolute; opacity: 0; pointer-events: none; }
  .choice > span { display: flex; flex-direction: column; gap: 2px; font-size: 14px; }
  .choice.on { border-color: var(--accent); background: var(--accent-muted); }
  .choice:has(input:focus-visible) { outline: 2px solid var(--accent); outline-offset: 2px; }
</style>
