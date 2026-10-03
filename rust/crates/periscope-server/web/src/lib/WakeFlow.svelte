<!-- Waking a saved host or an agent computer, as the app does
     (lib/features/wake/wake_dialog.dart), signing in to its router first if
     it's woken through one (its Wake Through, or the Wake Router the server
     picks for its network), then waiting with the app's beacon until it's up
     (the host's service answers, or the computer's agent is back online),
     resending every 15 seconds, for up to two minutes. Mode 'wake' (a plain
     Wake) says it's awake and offers Connect; mode 'connect' asks "Wake and
     Connect?" first ([ask] false skips the question, when a Wake and Connect
     button already asked it) and connects once it's up. For a computer,
     [path] is its wake (`/devices/{id}/wake`) and [up] tells whether it's on
     (deviceUp). onDone(result): 'connect' (it's up and Connect was pressed),
     'awake' (up, closed), 'waiting' (closed while still waiting: the page
     watches on), 'closed' (after it didn't answer or couldn't be sent);
     'up' or 'anyway' (connect mode: connect now), or 'cancel'. -->
<script>
  import { onDestroy } from 'svelte';
  import { api } from './api.js';
  import Modal from './Modal.svelte';
  import Icon from './Icon.svelte';
  import SshSignIn from './SshSignIn.svelte';
  import { toast } from './toast.svelte.js';
  import { appearance } from './appearance.svelte.js';
  import { typed, wakeVia, sendWake, isUp, deviceUp, routerOf } from './wake.js';

  let { host, hosts = null, mode = 'wake', ask = true, path = null, up = null, onDone } = $props();

  const POLL = 2000;
  const RESEND = 15000;
  const TIMEOUT = 120000;

  // svelte-ignore state_referenced_locally
  const wakePath = path ?? `/hosts/${host.id}/wake`;
  // A computer is up once its agent is back online; a host, once its service answers.
  // svelte-ignore state_referenced_locally
  const answers = up ?? (path ? (h) => deviceUp(h.id) : isUp);

  let step = $state(null); // 'confirm' | 'login' | 'wait'
  let via = $state(null);
  let login = $state(null);
  // The wait: sending, waiting, up, timedout or failed.
  let phase = $state('sending');
  let elapsed = $state(0);
  let sent = $state(0);
  let failure = $state('');
  // Whether a wake went straight to its address (the server says `unicast`),
  // which only works while the last router remembers it; and where the last
  // one went, for the line under the body.
  let caveat = $state(false);
  let where = $state('');
  let run = 0;
  let finished = false;

  const protocols = { ssh: 'SSH', rdp: 'RDP', vnc: 'VNC' };
  const clock = (ms) => `${Math.floor(ms / 60000)}:${String(Math.floor(ms / 1000) % 60).padStart(2, '0')}`;

  function done(result, answer) {
    if (finished) return;
    finished = true;
    run++;
    onDone?.(result, answer);
  }

  async function begin() {
    // A computer has no Wake Through: the server says when a router's needed.
    if (!path) {
      const list = hosts ?? (await api('GET', '/hosts').catch(() => ({ hosts: [] }))).hosts;
      via = wakeVia(host, list);
      if (host.options?.wake_via && !via) {
        toast(`The host ${host.label} is woken through isn't there any more. Change Wake Through in Edit.`, { error: true });
        done('cancel');
        return;
      }
    }
    // Asks first only with Confirm Before Waking on, as the app does.
    if (ask && appearance.confirmWake) step = 'confirm';
    else next();
  }
  begin();

  // After the question: the router's sign-in if it's needed, else the wake.
  function next() {
    if (via && !typed[via.client]) {
      openLogin();
      return;
    }
    wait(false);
  }

  function openLogin(hostKey = null) {
    const t = via ? typed[via.client] : null;
    login = { username: t?.username || via?.username || '', method: t?.key ? 'key' : 'password', password: t?.password ?? '', key: t?.key ?? '', passphrase: t?.passphrase ?? '', ask: hostKey, error: '', busy: false };
    step = 'login';
  }

  // The server asked for a router's sign-in: the router it named is the one to
  // sign in to (a Wake Router it picked, where none was known here). True if
  // that's a router whose sign-in was typed already, to send with at once.
  let retried = false;
  function heard(r) {
    const named = routerOf(r);
    if (named && via?.client !== named.client) via = named;
    if (r.ask === 'login' && via && typed[via.client] && !retried) {
      retried = true;
      return true;
    }
    if (r.ask === 'hostkey') openLogin(r);
    else openLogin();
    return false;
  }

  async function submitLogin(trust = null) {
    const l = login;
    l.busy = true;
    l.error = '';
    const creds = { username: l.username, password: l.method === 'password' ? l.password : '', key: l.method === 'key' ? l.key : '', passphrase: l.method === 'key' ? l.passphrase : '' };
    try {
      const r = await sendWake(wakePath, via, { creds, trust });
      l.busy = false;
      if (r.ask === 'hostkey') {
        l.ask = r;
        return;
      }
      if (r.ask) {
        l.error = 'Sign in to wake it.';
        return;
      }
      // That was the first wake.
      wait(true, r);
    } catch (e) {
      l.busy = false;
      l.error = e.message;
    }
  }

  // The wait, as WakeAndWait in the app: resent every 15 seconds (the first is
  // often lost while a switch port settles), the service checked every two.
  async function wait(alreadySent, first = null) {
    const mine = ++run;
    step = 'wait';
    phase = 'sending';
    failure = '';
    elapsed = 0;
    sent = 0;
    caveat = false;
    where = '';
    const start = Date.now();
    let lastSend = start;
    const live = () => mine === run;
    const tick = setInterval(() => { if (live()) elapsed = Date.now() - start; }, 500);
    try {
      let r = first;
      if (!alreadySent) {
        try {
          r = await sendWake(wakePath, via);
        } catch (e) {
          if (!live()) return;
          phase = 'failed';
          failure = e.message;
          return;
        }
        if (!live()) return;
        if (r.ask) {
          step = null;
          if (heard(r)) wait(false);
          return;
        }
      }
      sent = 1;
      heardFrom(r);
      phase = 'waiting';
      while (live() && Date.now() - start < TIMEOUT) {
        await new Promise((ok) => setTimeout(ok, POLL));
        if (!live()) return;
        if (await answers(host)) {
          if (!live()) return;
          phase = 'up';
          // A beat so "awake" registers before the session replaces it.
          if (mode === 'connect') setTimeout(() => { if (live()) done('up'); }, 450);
          return;
        }
        if (Date.now() - lastSend >= RESEND) {
          lastSend = Date.now();
          try {
            const again = await sendWake(wakePath, via, { again: true });
            if (!again.ask) {
              sent++;
              heardFrom(again);
            }
          } catch {
            // Still waiting: the next resend may get through.
          }
        }
      }
      if (live()) phase = 'timedout';
    } finally {
      clearInterval(tick);
      if (live()) elapsed = Date.now() - start;
    }
  }

  // What an answer says about the wake: straight to its address (the
  // server's `unicast`), through a router, or through computers on its network.
  function heardFrom(r) {
    caveat = caveat || r?.unicast === true;
    where = r?.via ? `${r.via}${r.on?.length ? ` (${r.on.join(', ')})` : ''}` : (r?.through ?? []).join('  ');
  }

  // Closing a plain Wake: while it still waits, the page watches on.
  function close() {
    if (mode === 'connect') done('cancel');
    else done(phase === 'up' ? 'awake' : phase === 'sending' || phase === 'waiting' ? 'waiting' : 'closed');
  }

  onDestroy(() => { run++; });

  const color = $derived(phase === 'up' ? 'var(--online)' : phase === 'timedout' || phase === 'failed' ? 'var(--danger)' : 'var(--accent)');
  const active = $derived(phase === 'sending' || phase === 'waiting');
  const title = $derived(
    phase === 'up' ? `${host.label} Is Awake`
    : phase === 'timedout' ? `${host.label} Did Not Answer`
    : phase === 'failed' ? "Couldn't Send the Wake"
    : `Waking ${host.label}`,
  );
  const body = $derived(
    phase === 'sending' ? 'Sending the wake.'
    : phase === 'waiting'
      ? path
        ? `Waiting for ${host.label} to come online. ${sent === 1 ? '1 wake' : `${sent} wakes`} sent, ${clock(elapsed)} so far.`
        : `Waiting for ${protocols[host.protocol] ?? host.protocol} on port ${host.port} to answer. ${sent === 1 ? '1 wake' : `${sent} wakes`} sent, ${clock(elapsed)} so far.`
    : phase === 'up' ? (mode === 'connect' ? 'Connecting now.' : "It's ready.")
    : phase === 'timedout'
      ? caveat
        ? 'The wake went out, but nothing answered in time. If the host is on another network, the router may have forgotten its address while it slept. Waking it through a router on its network makes it reliable.'
        : "The wake went out, but nothing answered in time. Check that Wake-on-LAN is enabled in the host's firmware and network settings."
      : failure,
  );
</script>

{#if step === 'confirm'}
  <Modal title={mode === 'connect' ? 'Wake and Connect?' : 'Wake Host?'} onClose={() => done('cancel')}>
    {#snippet children()}
      <p class="muted">{mode === 'connect' ? `${host.label} isn't answering. Wake it and connect when it's up?` : `Wake ${host.label}?`}</p>
    {/snippet}
    {#snippet footer()}
      <button class="button text" type="button" onclick={() => done('cancel')}>Cancel</button>
      <button class="button primary" type="button" onclick={() => { step = null; next(); }}><Icon name="bolt" size={16} />{mode === 'connect' ? 'Wake and Connect' : 'Wake'}</button>
    {/snippet}
  </Modal>
{:else if step === 'login'}
  <Modal title={`Wake ${host.label}`} onClose={() => done('cancel')}>
    {#snippet children(close)}
      <SshSignIn plain idPrefix="wf" bind:username={login.username} bind:method={login.method} bind:password={login.password}
        bind:key={login.key} bind:passphrase={login.passphrase} ask={login.ask} error={login.error} busy={login.busy}
        submitLabel={login.busy ? 'Waking…' : 'Wake'} trustLabel="Trust and Wake"
        note={`${via.label} wakes it from its own network. Sign in to it; this isn't saved.`}
        onSubmit={() => submitLogin()} onTrust={(fp) => submitLogin(fp)} onDistrust={() => (login.ask = null)} onCancel={close} />
    {/snippet}
  </Modal>
{:else if step === 'wait'}
  <Modal title="" onClose={close}>
    {#snippet children()}
      <div class="wake" style:--beacon={color}>
        <div class="beacon" class:active aria-hidden="true">
          <span class="core"></span>
          {#if active}<span class="ring"></span><span class="ring r2"></span><span class="ring r3"></span>{:else}<span class="still"></span>{/if}
          <span class="glyph"><Icon name={phase === 'up' ? 'check' : phase === 'timedout' || phase === 'failed' ? 'timer-off' : 'bolt'} size={36} /></span>
        </div>
        <h3>{title}</h3>
        <p class="muted" aria-live="polite">{body}</p>
        {#if phase === 'waiting' && where}<p class="where">{where}</p>{/if}
      </div>
    {/snippet}
    {#snippet footer()}
      <div class="actions">
        {#if mode === 'connect'}
          <button class="button text" type="button" onclick={() => done('cancel')}>Cancel</button>
          {#if phase === 'timedout'}<button class="button" type="button" onclick={() => wait(false)}>Keep Trying</button>{/if}
          {#if phase !== 'up'}<button class="button primary" type="button" onclick={() => done('anyway')}>Connect Anyway</button>{/if}
        {:else}
          <button class="button text" type="button" onclick={close}>Close</button>
          {#if phase === 'up'}<button class="button primary" type="button" onclick={() => done('connect')}>Connect</button>{/if}
          {#if phase === 'timedout'}<button class="button primary" type="button" onclick={() => wait(false)}>Keep Trying</button>{/if}
        {/if}
      </div>
    {/snippet}
  </Modal>
{/if}

<style>
  .wake { display: flex; flex-direction: column; align-items: center; text-align: center; max-width: 380px; margin: -12px auto 0; }
  .wake h3 { margin: 16px 0 8px; font-size: 17px; text-wrap: balance; }
  .wake p { margin: 0; font-size: 14px; line-height: 1.5; }
  .wake .where { margin-top: 12px; font-family: var(--mono); font-size: 11px; color: var(--text-3); overflow-wrap: anywhere; }
  .beacon { position: relative; width: 120px; height: 120px; color: var(--beacon); }
  .beacon > span { position: absolute; left: 50%; top: 50%; border-radius: 50%; transform: translate(-50%, -50%); }
  .core { width: 60px; height: 60px; background: color-mix(in srgb, var(--beacon) 14%, transparent); }
  .still { width: 60px; height: 60px; border: 1.5px solid color-mix(in srgb, var(--beacon) 60%, transparent); }
  .ring { width: 60px; height: 60px; border: 1.5px solid var(--beacon); opacity: 0; animation: ping 1.8s cubic-bezier(0, 0, 0.58, 1) infinite; }
  .r2 { animation-delay: -0.6s; }
  .r3 { animation-delay: -1.2s; }
  .glyph { display: inline-flex; transition: color 250ms; }
  @keyframes ping {
    from { width: 60px; height: 60px; opacity: 0.55; }
    to { width: 120px; height: 120px; opacity: 0; }
  }
  @media (prefers-reduced-motion: reduce) {
    .ring { animation: none; opacity: 0.3; }
    .r2, .r3 { display: none; }
  }
  .actions { display: flex; justify-content: center; gap: 8px; flex-wrap: wrap; width: 100%; }
</style>
