<!-- Waking a saved host, as the app does (lib/features/wake/wake_dialog.dart):
     mode 'wake' sends it (signing in to its router first if it's woken
     through one) and hands back; mode 'connect' asks "Wake and Connect?",
     then waits with the app's beacon until the host's service answers,
     resending every 15 seconds, for up to two minutes ([ask] false skips the
     question, when a Wake and Connect button already asked it). onDone(result, answer):
     'sent' (wake), 'up' or 'anyway' (connect now), or 'cancel'. -->
<script>
  import { onDestroy } from 'svelte';
  import { api } from './api.js';
  import Modal from './Modal.svelte';
  import Icon from './Icon.svelte';
  import PasswordInput from './PasswordInput.svelte';
  import { toast } from './toast.svelte.js';
  import { typed, wakeVia, sendWake, isUp, wentThrough } from './wake.js';
  import { readKeyFile } from './keyfile.js';

  let { host, hosts = null, mode = 'wake', ask = true, onDone } = $props();

  const POLL = 2000;
  const RESEND = 15000;
  const TIMEOUT = 120000;

  let step = $state(null); // 'confirm' | 'login' | 'wait'
  let via = $state(null);
  let login = $state(null);
  // The wait: sending, waiting, up, timedout or failed.
  let phase = $state('sending');
  let elapsed = $state(0);
  let sent = $state(0);
  let failure = $state('');
  let throughRouter = $state(false);
  let run = 0;
  let finished = false;
  let keyFile = $state();

  async function chooseKey(e) {
    const file = e.currentTarget.files?.[0];
    e.currentTarget.value = '';
    try {
      const text = await readKeyFile(file);
      if (text && login) login.key = text;
    } catch (err) {
      toast(err.message, { error: true });
    }
  }

  const protocols = { ssh: 'SSH', rdp: 'RDP', vnc: 'VNC' };
  const clock = (ms) => `${Math.floor(ms / 60000)}:${String(Math.floor(ms / 1000) % 60).padStart(2, '0')}`;

  function done(result, answer) {
    if (finished) return;
    finished = true;
    run++;
    onDone?.(result, answer);
  }

  async function begin() {
    const list = hosts ?? (await api('GET', '/hosts').catch(() => ({ hosts: [] }))).hosts;
    via = wakeVia(host, list);
    if (host.options?.wake_via && !via) {
      toast(`The host ${host.label} is woken through isn't there any more. Change Wake Through in Edit.`, { error: true });
      done('cancel');
      return;
    }
    if (mode === 'connect' && ask) step = 'confirm';
    else next();
  }
  begin();

  // After the question: the router's sign-in if it's needed, else the wake.
  function next() {
    if (via && !typed[via.client]) {
      login = { username: via.username ?? '', method: 'password', password: '', key: '', passphrase: '', ask: null, error: '', busy: false };
      step = 'login';
      return;
    }
    if (mode === 'connect') wait(false);
    else send();
  }

  // The plain Wake: send it once and say so.
  async function send() {
    try {
      const r = await sendWake(host, via);
      if (r.ask) {
        next();
        return;
      }
      toast(`Wake sent to ${host.label}${wentThrough(r)}.`);
      done('sent', r);
    } catch (e) {
      toast(e.message, { error: true });
      done('cancel');
    }
  }

  async function submitLogin(trust = null) {
    const l = login;
    l.busy = true;
    l.error = '';
    const creds = { username: l.username, password: l.method === 'password' ? l.password : '', key: l.method === 'key' ? l.key : '', passphrase: l.method === 'key' ? l.passphrase : '' };
    try {
      const r = await sendWake(host, via, { creds, trust });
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
      if (mode === 'connect') wait(true, r);
      else {
        toast(`Wake sent to ${host.label}${wentThrough(r)}.`);
        done('sent', r);
      }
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
    const start = Date.now();
    let lastSend = start;
    const live = () => mine === run;
    const tick = setInterval(() => { if (live()) elapsed = Date.now() - start; }, 500);
    try {
      let r = first;
      if (!alreadySent) {
        try {
          r = await sendWake(host, via);
        } catch (e) {
          if (!live()) return;
          phase = 'failed';
          failure = e.message;
          return;
        }
        if (!live()) return;
        if (r.ask) {
          step = null;
          next();
          return;
        }
      }
      sent = 1;
      throughRouter = !!r?.via;
      phase = 'waiting';
      while (live() && Date.now() - start < TIMEOUT) {
        await new Promise((ok) => setTimeout(ok, POLL));
        if (!live()) return;
        if (await isUp(host)) {
          if (!live()) return;
          phase = 'up';
          // A beat so "awake" registers before the session replaces it.
          setTimeout(() => { if (live()) done('up'); }, 450);
          return;
        }
        if (Date.now() - lastSend >= RESEND) {
          lastSend = Date.now();
          try {
            const again = await sendWake(host, via, { again: true });
            if (!again.ask) sent++;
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
    : phase === 'waiting' ? `Waiting for ${protocols[host.protocol] ?? host.protocol} on port ${host.port} to answer. ${sent === 1 ? '1 wake' : `${sent} wakes`} sent, ${clock(elapsed)} so far.`
    : phase === 'up' ? 'Connecting now.'
    : phase === 'timedout'
      ? throughRouter
        ? "The wake went out, but nothing answered in time. Check that Wake-on-LAN is enabled in the host's firmware and network settings."
        : 'The wake went out, but nothing answered in time. If the host is on another network, the router may have forgotten its address while it slept. Waking it through a router on its network makes it reliable.'
      : failure,
  );
</script>

{#if step === 'confirm'}
  <Modal title="Wake and Connect?" onClose={() => done('cancel')}>
    {#snippet children()}
      <p class="muted">{host.label} isn't answering. Wake it and connect when it's up?</p>
    {/snippet}
    {#snippet footer()}
      <button class="button text" type="button" onclick={() => done('cancel')}>Cancel</button>
      <button class="button primary" type="button" onclick={() => { step = null; next(); }}><Icon name="bolt" size={16} />Wake and Connect</button>
    {/snippet}
  </Modal>
{:else if step === 'login'}
  <Modal title={`Wake ${host.label}`} onClose={() => done('cancel')}>
    {#snippet children(close)}
      <form class="form" onsubmit={(e) => { e.preventDefault(); submitLogin(); }}>
        <p class="muted small">{via.label} wakes it from its own network. Sign in to it; this isn't saved.</p>
        {#if login.ask}
          <div class="warn" role="alert">
            <b>{login.ask.changed ? "This host's key has changed." : 'A new host key.'}</b>
            <span>{login.ask.changed ? 'It could be a reinstall, or someone in the way. Only trust it if you know why.' : 'This is the first time here. Check the fingerprint if you can.'}</span>
            <code>{login.ask.fingerprint}</code>
            <div class="end">
              <button class="button text" type="button" onclick={() => (login.ask = null)}>Don't Trust</button>
              <button class="button primary" type="button" disabled={login.busy} onclick={() => submitLogin(login.ask.fingerprint)}>Trust and Wake</button>
            </div>
          </div>
        {/if}
        <div class="field"><label for="wf-user">Username</label><input id="wf-user" bind:value={login.username} autocapitalize="off" autocomplete="username" required></div>
        <div class="seg" role="group" aria-label="Sign in with">
          <button type="button" class:on={login.method === 'password'} aria-pressed={login.method === 'password'} onclick={() => (login.method = 'password')}>Password</button>
          <button type="button" class:on={login.method === 'key'} aria-pressed={login.method === 'key'} onclick={() => (login.method = 'key')}>Private Key</button>
        </div>
        {#if login.method === 'password'}
          <div class="field"><label for="wf-pass">Password</label><PasswordInput id="wf-pass" bind:value={login.password} autocomplete="current-password" /></div>
        {:else}
          <div class="field">
            <label for="wf-key">Private Key</label>
            <textarea id="wf-key" rows="6" bind:value={login.key} placeholder="-----BEGIN OPENSSH PRIVATE KEY-----" spellcheck="false" autocomplete="off"></textarea>
            <input class="hidden-file" type="file" bind:this={keyFile} onchange={chooseKey} tabindex="-1" aria-hidden="true">
            <button class="button key-file" type="button" onclick={() => keyFile?.click()}><Icon name="upload-file" size={18} />Choose Key File</button>
          </div>
          <div class="field"><label for="wf-phrase">Passphrase (If It Has One)</label><PasswordInput id="wf-phrase" bind:value={login.passphrase} autocomplete="off" /></div>
        {/if}
        {#if login.error}<p class="error" role="alert">{login.error}</p>{/if}
        <div class="end">
          <button class="button text" type="button" onclick={close}>Cancel</button>
          <button class="button primary" disabled={login.busy}>{login.busy ? 'Waking…' : 'Wake'}</button>
        </div>
      </form>
    {/snippet}
  </Modal>
{:else if step === 'wait'}
  <Modal title="" onClose={() => done('cancel')}>
    {#snippet children()}
      <div class="wake" style:--beacon={color}>
        <div class="beacon" class:active aria-hidden="true">
          <span class="core"></span>
          {#if active}<span class="ring"></span><span class="ring r2"></span><span class="ring r3"></span>{:else}<span class="still"></span>{/if}
          <span class="glyph"><Icon name={phase === 'up' ? 'check' : phase === 'timedout' || phase === 'failed' ? 'timer-off' : 'bolt'} size={36} /></span>
        </div>
        <h3>{title}</h3>
        <p class="muted" aria-live="polite">{body}</p>
      </div>
    {/snippet}
    {#snippet footer()}
      <div class="actions">
        <button class="button text" type="button" onclick={() => done('cancel')}>Cancel</button>
        {#if phase === 'timedout'}<button class="button" type="button" onclick={() => wait(false)}>Keep Trying</button>{/if}
        {#if phase !== 'up'}<button class="button primary" type="button" onclick={() => done('anyway')}>Connect Anyway</button>{/if}
      </div>
    {/snippet}
  </Modal>
{/if}

<style>
  .form { display: flex; flex-direction: column; gap: 14px; }
  .end { display: flex; justify-content: flex-end; gap: 8px; flex-wrap: wrap; }
  .small { font-size: 13px; margin: 0; }
  .key-file { align-self: flex-start; }
  .hidden-file { display: none; }
  .seg { display: inline-flex; border: 1px solid var(--border-strong); border-radius: var(--radius); overflow: hidden; align-self: flex-start; }
  .seg button { padding: 8px 14px; border: 0; background: transparent; color: var(--text-2); font: inherit; cursor: pointer; }
  .seg button.on { background: var(--accent-soft, var(--high)); color: var(--accent); font-weight: 600; }
  .warn { display: flex; flex-direction: column; gap: 8px; padding: 14px; border: 1px solid var(--asleep); border-radius: var(--radius); }
  .warn code { font-size: 12.5px; overflow-wrap: anywhere; }

  .wake { display: flex; flex-direction: column; align-items: center; text-align: center; max-width: 380px; margin: -12px auto 0; }
  .wake h3 { margin: 16px 0 8px; font-size: 17px; text-wrap: balance; }
  .wake p { margin: 0; font-size: 14px; line-height: 1.5; }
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
