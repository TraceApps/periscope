<!-- Sleep, Restart or Shut Down for a machine, as the app's Power panel
     (power_sheet.dart). One of the server's computers (device) is asked
     through its own agent: picked, confirmed (restart and shut down), then
     the server asks and answers with what the computer said. A saved host,
     or a computer whose agent can't be asked (offline, too old), goes
     through the saved SSH host at the same address: signed in to (nothing
     is kept), then carried out over that SSH connection. With no SSH host
     for a saved host's machine, it offers to add one, as the app's Add SSH
     Login. -->
<script>
  import { api } from './api.js';
  import Icon from './Icon.svelte';
  import Modal from './Modal.svelte';
  import Spinner from './Spinner.svelte';
  import PasswordInput from './PasswordInput.svelte';
  import SshSignIn from './SshSignIn.svelte';
  import SshPrompts from './SshPrompts.svelte';
  import PowerTiles from './PowerTiles.svelte';
  import { powerRouteFor, powerActionsFor, agentPowerFor, powerFailureText } from './power.js';
  import { agentPowerTiles, tileAction } from './restart.js';
  import { t } from './i18n.js';

  // onBeforeRun: the sessions to the machine close first (they'd only drop);
  // onDone(action, text, restart): it accepted (restart: where a restart
  // has got to, as the server's listing words it, for Restart and Restart
  // in Safe Mode through the agent).
  // device: the server's computer this is (as its list gives it).
  let { host, device = null, onClose, onBeforeRun = () => {}, onDone = () => {} } = $props();

  // Through the agent: every action, or Restart alone from a service agent
  // that predates Power.
  const agent = $derived(device ? agentPowerFor(device) : null);
  const viaAgent = $derived(agent === 'all' || agent === 'restart');

  let hosts = $state(null);
  let loadError = $state('');
  // pick, confirm, signin, prompts, working, sudo or failed.
  let stage = $state('pick');
  let action = $state(null);
  let adding = $state(false);
  let addError = $state('');
  // The SSH sign-in, typed each time.
  let username = $state('');
  let method = $state('password');
  let password = $state('');
  let key = $state('');
  let passphrase = $state('');
  let ask = $state(null);
  let error = $state('');
  let prompts = $state(null);
  let answers = $state([]);
  let session = '';
  let socket = null;
  let typed = '';
  // The account's password for sudo, when the machine asks.
  let sudo = $state('');
  let sudoWrong = $state(false);
  let failure = $state('');

  const route = $derived(hosts ? powerRouteFor(hosts, host) : null);
  const os = $derived(host?.options?.os?.id ?? route?.options?.os?.id ?? null);
  // Through the agent, the tiles its computer has (restart.js): Restart in
  // Safe Mode where it can, Restart Normally in Safe Mode.
  const actions = $derived(viaAgent ? agentPowerTiles(device) : powerActionsFor(os));
  const label = $derived(host?.label ?? '');
  const TILES = {
    sleep: { title: t('powerSleep'), icon: 'moon', tint: 'sleep' },
    restart: { title: t('powerRestart'), icon: 'repeat', tint: 'accent' },
    restart_normally: { title: t('powerRestartNormally'), icon: 'repeat', tint: 'accent' },
    restart_safe: { title: t('powerRestartSafe'), icon: 'toolbox', tint: 'accent' },
    shutdown: { title: t('powerShutDown'), icon: 'power', tint: 'danger' },
  };
  const askedText = (a) => ({ sleep: t('powerSleepAsked', { host: label }), restart: t('powerRestartAsked', { host: label }), restart_safe: t('powerRestartSafeAsked', { host: label }), shutdown: t('powerShutDownAsked', { host: label }) })[a];
  const doneText = (a) => ({ sleep: t('powerSleeping', { host: label }), restart: t('powerRestarting', { host: label }), restart_safe: t('powerRestartingSafe', { host: label }), shutdown: t('powerShuttingDown', { host: label }) })[a];

  async function load() {
    try {
      hosts = (await api('GET', '/hosts')).hosts ?? [];
      loadError = '';
    } catch (e) {
      loadError = e.message;
    }
  }
  $effect(() => {
    // The saved hosts are only needed for the way over SSH.
    if (!viaAgent) load();
    return () => closeSocket();
  });

  // As the app's Add SSH Login: the same machine, name, user and group, over
  // SSH on its usual port; then on to the actions.
  async function addSsh() {
    adding = true;
    addError = '';
    try {
      await api('POST', '/hosts', { label: host.label, protocol: 'ssh', address: host.address, port: 22, username: host.username ?? '', group: host.mine ? (host.group ?? '') : '', auth: 'auto', options: {} });
      await load();
    } catch (e) {
      addError = e.message;
    }
    adding = false;
  }

  function pick(tile) {
    const a = tileAction(tile);
    action = a;
    if (a === 'sleep') go();
    else stage = 'confirm';
  }

  // Confirmed (or Sleep, which isn't asked about): the agent is asked, or
  // the SSH host signed in to.
  function go() {
    if (viaAgent) askAgent();
    else toSignIn();
  }

  // The server asks the computer's agent and answers once it has accepted,
  // or with why it wouldn't, in words (offline, an agent to update, what
  // its system said).
  async function askAgent() {
    stage = 'working';
    failure = '';
    try {
      const r = await api('POST', `/devices/${device.id}/power`, { action });
      // Gone offline before answering: asked, but whether it's going isn't
      // known, so its sessions are left alone.
      if (r?.answered === false) {
        onDone(action, askedText(action), r?.restart ?? null);
        return;
      }
      // A restart keeps its sessions: they wait on their Restarting page.
      if (action !== 'restart' && action !== 'restart_safe') onBeforeRun();
      onDone(action, doneText(action), r?.restart ?? null);
    } catch (e) {
      failure = e.message;
      stage = 'failed';
    }
  }

  function toSignIn() {
    username = route?.username || host?.username || '';
    error = '';
    ask = null;
    stage = 'signin';
  }

  function closeSocket() {
    const s = socket;
    socket = null;
    session = '';
    try { s?.close(); } catch {}
  }

  // Signs in to the SSH host, as Browse Files does (its socket holds the
  // connection), then asks.
  function signIn(trust) {
    closeSocket();
    error = '';
    ask = null;
    prompts = null;
    typed = method === 'password' ? password : '';
    stage = 'working';
    const proto = location.protocol === 'https:' ? 'wss' : 'ws';
    const mine = new WebSocket(`${proto}://${location.host}/api/hosts/${route.id}/files`);
    socket = mine;
    mine.onopen = () => {
      mine.send(JSON.stringify({
        username, password: method === 'password' ? password : '', key: method === 'key' ? key : '',
        passphrase: method === 'key' ? passphrase : '', trust: trust ?? null,
      }));
    };
    mine.onmessage = (e) => {
      if (mine !== socket || typeof e.data !== 'string') return;
      const m = JSON.parse(e.data);
      if (m.type === 'ready') {
        password = '';
        key = '';
        passphrase = '';
        session = m.session;
        run('');
      } else if (m.type === 'prompts') {
        prompts = m;
        answers = m.prompts.map(() => '');
        stage = 'prompts';
      } else if (m.type === 'hostkey') {
        ask = m;
        stage = 'signin';
      } else if (m.type === 'error') {
        error = [t('powerUnreachable', { host: route.label }), m.error].filter(Boolean).join(' ');
        stage = 'signin';
      }
    };
    mine.onclose = () => {
      if (mine !== socket) return;
      socket = null;
      if (stage === 'working' && !session) { error ||= t('powerUnreachable', { host: route.label }); stage = 'signin'; }
    };
  }

  function answer() {
    if (socket?.readyState !== 1) return;
    socket.send(JSON.stringify({ type: 'answers', answers }));
    prompts = null;
    stage = 'working';
  }

  function cancelPrompts() {
    try { socket?.send(JSON.stringify({ type: 'answers', answers: null })); } catch {}
    prompts = null;
    closeSocket();
    stage = 'signin';
  }

  // Carries it out; the sign-in's password is tried for sudo before asking.
  async function run(withPassword) {
    stage = 'working';
    failure = '';
    try {
      let r = await api('POST', `/terminal/${session}/power`, { action, password: withPassword });
      if (r.result === 'password' && !withPassword && typed) {
        r = await api('POST', `/terminal/${session}/power`, { action, password: typed });
        if (r.result === 'wrong_password') r = { result: 'password' };
      }
      if (r.result === 'done') {
        closeSocket();
        // Only now: a sign-in that failed or a password prompt that was
        // dismissed leaves the sessions as they were.
        onBeforeRun();
        onDone(action, doneText(action));
        return;
      }
      if (r.result === 'password' || r.result === 'wrong_password') {
        sudoWrong = r.result === 'wrong_password';
        sudo = '';
        stage = 'sudo';
        return;
      }
      failure = powerFailureText(t('powerFailed', { host: label }), r.message);
    } catch (e) {
      failure = powerFailureText(t('powerFailed', { host: label }), e.message);
    }
    stage = 'failed';
  }

  const title = $derived(
    stage === 'confirm' ? (action === 'restart' ? t('powerRestartTitle', { host: label }) : action === 'restart_safe' ? t('powerRestartSafeTitle', { host: label }) : t('powerShutDownTitle', { host: label }))
      : stage === 'signin' || stage === 'prompts' ? t('sshSignInTo', { host: route?.label ?? label })
      : stage === 'sudo' ? t('powerPasswordTitle')
      : t('powerTitle', { host: label }),
  );
</script>

<Modal {title} {onClose}>
  {#snippet children(close)}
    {#if stage === 'pick'}
      {#if viaAgent}
        <p class="muted via">{t('powerThroughAgent')}</p>
        <PowerTiles {actions} mac={!!host?.options?.mac || !!device?.can_wake || !!device?.macs?.length} onPick={pick} />
        {#if agent === 'restart'}
          <p class="muted closes"><Icon name="warning" size={16} />{t('powerAgentOldRestart', { host: label })}</p>
        {:else if device.runs_as !== 'service'}
          <p class="muted closes"><Icon name="warning" size={16} />{t('powerAgentPerson')}</p>
        {/if}
        <!-- Through the agent a restart keeps its sessions, which come back by themselves. -->
        <p class="muted closes"><Icon name="warning" size={16} />{t('powerSessionsWait')}</p>
      {:else if !hosts}
        {#if loadError}<p class="error" role="alert">{loadError}</p><div class="row end"><button class="button" type="button" onclick={load}>{t('commonTryAgain')}</button></div>{:else}<Spinner />{/if}
      {:else if !route && agent}
        <!-- A computer whose agent can't be asked, with no SSH login either. -->
        <div class="notice"><div class="line"><Icon name={agent === 'offline' ? 'warning-circle' : 'arrow-circle-up'} size={20} />
          <span>{agent === 'offline' ? t('powerAgentOffline', { host: label }) : t('powerAgentOld', { host: label })}</span></div></div>
      {:else if !route}
        <div class="notice">
          <div class="line"><Icon name="terminal-window" size={20} /><span>{t('powerNeedsSsh')}</span></div>
          {#if addError}<p class="error" role="alert">{addError}</p>{/if}
          <div class="row end"><button class="button primary" type="button" disabled={adding} onclick={addSsh}><Icon name="plus" size={18} />{t('powerAddSsh')}</button></div>
        </div>
      {:else if !actions.length}
        <div class="notice"><div class="line"><Icon name="prohibit" size={20} /><span>{t('powerUnsupported')}</span></div></div>
      {:else}
        <p class="muted via">{route.id === host.id ? t('powerOverSsh') : t('powerThrough', { host: route.label })}</p>
        <PowerTiles {actions} mac={!!host?.options?.mac || !!device?.can_wake || !!device?.macs?.length} onPick={pick} />
        <p class="muted closes"><Icon name="warning" size={16} />{t('powerClosesSessions')}</p>
      {/if}
    {:else if stage === 'confirm'}
      <!-- Safe Mode: what it is, and the sign-in and network it may need. -->
      {#if action === 'restart_safe'}<p>{t('powerRestartSafeConfirm')}</p>{/if}
      <p>{t('powerConfirmBody')}</p>
      <div class="row end">
        <button class="button text" type="button" onclick={() => (stage = 'pick')}>{t('commonCancel')}</button>
        <button class="button {action === 'shutdown' ? 'danger' : 'primary'}" type="button" onclick={go}>{action === 'restart' ? t('powerRestart') : action === 'restart_safe' ? t('powerRestartSafe') : t('powerShutDown')}</button>
      </div>
    {:else if stage === 'signin'}
      <SshSignIn plain bind:username bind:method bind:password bind:key bind:passphrase {ask} {error} idPrefix="pw-{host.id}"
        submitLabel={TILES[action].title} trustLabel={t('powerTrust')}
        onSubmit={() => signIn(null)} onTrust={(fp) => signIn(fp)} onDistrust={() => (ask = null)} onCancel={() => (stage = 'pick')} />
    {:else if stage === 'prompts' && prompts}
      <SshPrompts {prompts} bind:answers title={t('sshSignInTo', { host: route.label })} idPrefix="pw-q-{host.id}" onAnswer={answer} onCancel={cancelPrompts} />
    {:else if stage === 'working'}
      <Spinner label={t('powerWorking', { host: label })} />
    {:else if stage === 'sudo'}
      <form class="sudo" onsubmit={(e) => { e.preventDefault(); if (sudo) run(sudo); }}>
        <p>{t('powerPasswordBody', { user: username, host: label })}</p>
        <div class="field">
          <label for="pw-sudo-{host.id}">{t('editorPassword')}</label>
          <PasswordInput id="pw-sudo-{host.id}" bind:value={sudo} autocomplete="current-password" />
        </div>
        {#if sudoWrong}<p class="error" role="alert">{t('powerPasswordWrong')}</p>{/if}
        <div class="row end">
          <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
          <button class="button {action === 'shutdown' ? 'danger' : 'primary'}" disabled={!sudo}>{TILES[action].title}</button>
        </div>
      </form>
    {:else if stage === 'failed'}
      <p class="error" role="alert">{failure}</p>
      <div class="row end">
        <button class="button text" type="button" onclick={close}>{t('commonClose')}</button>
        <button class="button primary" type="button" onclick={() => (viaAgent ? askAgent() : run(''))}>{t('commonTryAgain')}</button>
      </div>
    {/if}
  {/snippet}
</Modal>

<style>
  .row { display: flex; gap: var(--s2); flex-wrap: wrap; }
  .row.end { justify-content: flex-end; }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: var(--fs-meta); font-weight: 600; }
  p { margin: 0; }
  .via { margin-top: -8px; font-size: var(--fs-meta); }
  .notice { display: flex; flex-direction: column; gap: var(--s4); padding: var(--s4); border: 1px solid var(--border); border-radius: var(--r-md); background: var(--high); }
  .notice .line { display: flex; gap: var(--s3); align-items: flex-start; color: var(--text); }
  .notice .line :global(svg) { flex: none; color: var(--text-2); }
  .closes { display: flex; align-items: flex-start; gap: var(--s2); font-size: var(--fs-meta); }
  .closes :global(svg) { flex: none; margin-top: 2px; }
  .sudo { display: flex; flex-direction: column; gap: var(--s4); }
</style>
