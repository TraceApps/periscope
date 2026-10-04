<!-- Sleep, Restart or Shut Down for a remote desktop host's machine, as the
     app's Power panel (power_sheet.dart): through the saved SSH host at the
     same address, picked, confirmed (restart and shut down), signed in to
     (nothing is kept), then carried out over that SSH connection. With no
     SSH host for the machine, it offers to add one, as the app's Add SSH
     Login. -->
<script>
  import { api } from './api.js';
  import Icon from './Icon.svelte';
  import Modal from './Modal.svelte';
  import Spinner from './Spinner.svelte';
  import PasswordInput from './PasswordInput.svelte';
  import SshSignIn from './SshSignIn.svelte';
  import SshPrompts from './SshPrompts.svelte';
  import { powerRouteFor, powerActionsFor } from './power.js';

  // onBeforeRun: the sessions to the machine close first (they'd only drop);
  // onDone(action): it accepted.
  let { host, onClose, onBeforeRun = () => {}, onDone = () => {} } = $props();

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
  const actions = $derived(powerActionsFor(os));
  const label = $derived(host?.label ?? '');
  const TILES = {
    sleep: { title: 'Sleep', icon: 'bedtime', tint: 'sleep' },
    restart: { title: 'Restart', icon: 'restart', tint: 'accent' },
    shutdown: { title: 'Shut Down', icon: 'power', tint: 'danger' },
  };
  const body = (a) => ({
    sleep: host?.options?.mac ? 'Saves power until you wake it from Periscope.' : 'Set up Wake-on-LAN first if you want to wake it from here.',
    restart: 'Back in a minute or two.',
    shutdown: "Some machines can't be woken from off, only from sleep.",
  })[a];
  const doneText = (a) => ({ sleep: `${label} is going to sleep.`, restart: `${label} is restarting.`, shutdown: `${label} is shutting down.` })[a];

  async function load() {
    try {
      hosts = (await api('GET', '/hosts')).hosts ?? [];
      loadError = '';
    } catch (e) {
      loadError = e.message;
    }
  }
  $effect(() => {
    load();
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

  function pick(a) {
    action = a;
    if (a === 'sleep') toSignIn();
    else stage = 'confirm';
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
        error = `Couldn't sign in to ${route.label} over SSH. ${m.error}`;
        stage = 'signin';
      }
    };
    mine.onclose = () => {
      if (mine !== socket) return;
      socket = null;
      if (stage === 'working' && !session) { error ||= `Couldn't sign in to ${route.label} over SSH.`; stage = 'signin'; }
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
    onBeforeRun();
    try {
      let r = await api('POST', `/terminal/${session}/power`, { action, password: withPassword });
      if (r.result === 'password' && !withPassword && typed) {
        r = await api('POST', `/terminal/${session}/power`, { action, password: typed });
        if (r.result === 'wrong_password') r = { result: 'password' };
      }
      if (r.result === 'done') {
        closeSocket();
        onDone(action, doneText(action));
        return;
      }
      if (r.result === 'password' || r.result === 'wrong_password') {
        sudoWrong = r.result === 'wrong_password';
        sudo = '';
        stage = 'sudo';
        return;
      }
      failure = [`${label} didn't accept the request.`, r.message].filter(Boolean).join(' ');
    } catch (e) {
      failure = [`${label} didn't accept the request.`, e.message].filter(Boolean).join(' ');
    }
    stage = 'failed';
  }

  const title = $derived(
    stage === 'confirm' ? (action === 'restart' ? `Restart ${label}?` : `Shut Down ${label}?`)
      : stage === 'signin' || stage === 'prompts' ? `Sign In to ${route?.label ?? label}`
      : stage === 'sudo' ? 'Administrator Password'
      : `Power: ${label}`,
  );
</script>

<Modal {title} {onClose}>
  {#snippet children(close)}
    {#if stage === 'pick'}
      {#if !hosts}
        {#if loadError}<p class="error" role="alert">{loadError}</p><div class="row end"><button class="button" type="button" onclick={load}>Try Again</button></div>{:else}<Spinner />{/if}
      {:else if !route}
        <div class="notice">
          <div class="line"><Icon name="terminal" size={20} /><span>Power actions sign in over SSH. Add an SSH login for this machine to use them.</span></div>
          {#if addError}<p class="error" role="alert">{addError}</p>{/if}
          <div class="row end"><button class="button primary" type="button" disabled={adding} onclick={addSsh}><Icon name="plus" size={18} />Add SSH Login</button></div>
        </div>
      {:else if !actions.length}
        <div class="notice"><div class="line"><Icon name="warning" size={20} /><span>This device's SSH is its own command line, so Periscope can't run power actions on it.</span></div></div>
      {:else}
        <p class="muted via">{route.id === host.id ? 'Over SSH' : `Over SSH, through ${route.label}`}</p>
        <div class="tiles" class:across={actions.length > 1}>
          {#each actions as a (a)}
            <button class="tile" type="button" onclick={() => pick(a)}>
              <span class="dot {TILES[a].tint}"><Icon name={TILES[a].icon} size={21} /></span>
              <span class="words"><b>{TILES[a].title}</b><span class="muted">{body(a)}</span></span>
            </button>
          {/each}
        </div>
        <p class="muted closes"><Icon name="logout" size={16} />Open sessions to this machine close first.</p>
      {/if}
    {:else if stage === 'confirm'}
      <p>Anything unsaved on it is lost, for anyone using it.</p>
      <div class="row end">
        <button class="button text" type="button" onclick={() => (stage = 'pick')}>Cancel</button>
        <button class="button {action === 'shutdown' ? 'danger' : 'primary'}" type="button" onclick={toSignIn}>{action === 'restart' ? 'Restart' : 'Shut Down'}</button>
      </div>
    {:else if stage === 'signin'}
      <SshSignIn plain bind:username bind:method bind:password bind:key bind:passphrase {ask} {error} idPrefix="pw-{host.id}"
        submitLabel={TILES[action].title} trustLabel="Trust and Continue"
        onSubmit={() => signIn(null)} onTrust={(fp) => signIn(fp)} onDistrust={() => (ask = null)} onCancel={() => (stage = 'pick')} />
    {:else if stage === 'prompts' && prompts}
      <SshPrompts {prompts} bind:answers title={`Sign In to ${route.label}`} idPrefix="pw-q-{host.id}" onAnswer={answer} onCancel={cancelPrompts} />
    {:else if stage === 'working'}
      <Spinner label={`Asking ${label}…`} />
    {:else if stage === 'sudo'}
      <form class="sudo" onsubmit={(e) => { e.preventDefault(); if (sudo) run(sudo); }}>
        <p>{username} on {label} needs a password for this (sudo). It's used once and not saved.</p>
        <div class="field">
          <label for="pw-sudo-{host.id}">Password</label>
          <PasswordInput id="pw-sudo-{host.id}" bind:value={sudo} autocomplete="current-password" />
        </div>
        {#if sudoWrong}<p class="error" role="alert">That password didn't work. Try again.</p>{/if}
        <div class="row end">
          <button class="button text" type="button" onclick={close}>Cancel</button>
          <button class="button {action === 'shutdown' ? 'danger' : 'primary'}" disabled={!sudo}>{TILES[action].title}</button>
        </div>
      </form>
    {:else if stage === 'failed'}
      <p class="error" role="alert">{failure}</p>
      <div class="row end">
        <button class="button text" type="button" onclick={close}>Close</button>
        <button class="button primary" type="button" onclick={() => run('')}>Try Again</button>
      </div>
    {/if}
  {/snippet}
</Modal>

<style>
  .row { display: flex; gap: 8px; flex-wrap: wrap; }
  .row.end { justify-content: flex-end; }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: 13px; font-weight: 600; }
  p { margin: 0; }
  .via { margin-top: -8px; font-size: 13px; }
  .notice { display: flex; flex-direction: column; gap: 16px; padding: 16px; border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--high); }
  .notice .line { display: flex; gap: 12px; align-items: flex-start; color: var(--text); }
  .notice .line :global(svg) { flex: none; color: var(--text-2); }
  .tiles { display: flex; flex-direction: column; gap: 12px; }
  /* Side by side where there is room, as the app's. */
  @media (min-width: 600px) {
    .tiles.across { flex-direction: row; }
    .tiles.across .tile { flex: 1 1 0; flex-direction: column; }
  }
  .tile { display: flex; gap: 12px; align-items: flex-start; padding: 16px; border: 1px solid var(--border); border-radius: var(--radius-lg);
    background: var(--high); color: var(--text); font: inherit; text-align: left; cursor: pointer; }
  .tile:hover { border-color: var(--border-hover); }
  .tile:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .dot { flex: none; display: inline-flex; align-items: center; justify-content: center; width: 40px; height: 40px; border-radius: 50%; }
  .dot.sleep { color: var(--asleep); background: color-mix(in srgb, var(--asleep) 14%, transparent); }
  .dot.accent { color: var(--accent); background: color-mix(in srgb, var(--accent) 14%, transparent); }
  .dot.danger { color: var(--danger); background: color-mix(in srgb, var(--danger) 14%, transparent); }
  .words { display: flex; flex-direction: column; gap: 2px; }
  .words b { font-size: 15px; font-weight: 600; }
  .words .muted { font-size: 13px; }
  .closes { display: flex; align-items: center; gap: 8px; font-size: 13px; }
  .sudo { display: flex; flex-direction: column; gap: 16px; }
</style>
