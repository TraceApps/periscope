<!-- A terminal to a saved host: the server makes the SSH connection and passes
     the bytes over a WebSocket. Asks how to sign in each time (nothing is kept),
     and about a host key the first time, or when it has changed. -->
<script>
  import { Terminal } from '@xterm/xterm';
  import { FitAddon } from '@xterm/addon-fit';
  import '@xterm/xterm/css/xterm.css';
  import { api } from '../lib/api.js';
  import PasswordInput from '../lib/PasswordInput.svelte';

  let { id, onBack } = $props();
  let host = $state(null);
  let stage = $state('form');
  let method = $state('password');
  let username = $state('');
  let password = $state('');
  let key = $state('');
  let passphrase = $state('');
  let error = $state('');
  let ask = $state(null);
  let screen;
  let socket = null;
  let term = null;
  let fit = null;

  $effect(() => {
    api('GET', '/hosts').then((r) => {
      host = r.hosts.find((h) => h.id === id) ?? null;
      if (host) {
        username = host.username;
        document.title = `${host.label} · Terminal`;
      } else {
        error = 'No such host.';
      }
    }).catch((e) => (error = e.message));
    return () => close();
  });

  function close() {
    try { socket?.close(); } catch {}
    socket = null;
    term?.dispose();
    term = null;
  }

  function connect(trust) {
    error = '';
    ask = null;
    stage = 'connecting';
    const proto = location.protocol === 'https:' ? 'wss' : 'ws';
    socket = new WebSocket(`${proto}://${location.host}/api/hosts/${id}/terminal`);
    socket.binaryType = 'arraybuffer';
    let ready = false;
    socket.onopen = () => {
      // The terminal's size is known once it's drawn: a first guess to start.
      socket.send(JSON.stringify({
        username, password: method === 'password' ? password : '', key: method === 'key' ? key : '',
        passphrase: method === 'key' ? passphrase : '', trust: trust ?? null, cols: 100, rows: 30,
      }));
    };
    socket.onmessage = (e) => {
      if (typeof e.data === 'string') {
        const m = JSON.parse(e.data);
        if (m.type === 'ready') {
          ready = true;
          stage = 'terminal';
          queueMicrotask(startTerminal);
        } else if (m.type === 'hostkey') {
          ask = m;
          stage = 'form';
        } else if (m.type === 'error') {
          error = m.error;
          stage = 'form';
        } else if (m.type === 'closed') {
          stage = 'ended';
        }
      } else if (term) {
        term.write(new Uint8Array(e.data));
      }
    };
    socket.onclose = () => {
      if (ready && stage === 'terminal') stage = 'ended';
      else if (stage === 'connecting') { stage = 'form'; error ||= 'The connection closed.'; }
    };
  }

  function startTerminal() {
    term = new Terminal({ cursorBlink: true, fontFamily: 'ui-monospace, SFMono-Regular, Menlo, Consolas, monospace', fontSize: 14, scrollback: 5000 });
    fit = new FitAddon();
    term.loadAddon(fit);
    term.open(screen);
    fit.fit();
    const enc = new TextEncoder();
    term.onData((d) => socket?.readyState === 1 && socket.send(enc.encode(d)));
    const resize = () => {
      fit?.fit();
      if (socket?.readyState === 1 && term) socket.send(JSON.stringify({ type: 'resize', cols: term.cols, rows: term.rows }));
    };
    resize();
    term.focus();
    window.addEventListener('resize', resize);
    // Dropped keys: the password and key are gone from the page once in.
    password = '';
    key = '';
    passphrase = '';
  }
</script>

<header class="head">
  <button class="link" type="button" onclick={() => { close(); onBack(); }}>&larr; Computers</button>
  <h1>{host?.label ?? 'Terminal'}</h1>
  {#if host}<span class="muted">{host.username ? `${host.username}@` : ''}{host.address}{host.port !== 22 ? `:${host.port}` : ''}</span>{/if}
</header>

{#if stage === 'form' && host}
  <form class="card" onsubmit={(e) => { e.preventDefault(); connect(null); }}>
    {#if ask}
      <div class="warn" role="alert">
        <b>{ask.changed ? "This host's key has changed." : 'A new host key.'}</b>
        <span>{ask.changed ? 'It could be a reinstall, or someone in the way. Only trust it if you know why.' : 'This is the first time here. Check the fingerprint if you can.'}</span>
        <code>{ask.fingerprint}</code>
        <div class="row">
          <button class="button" type="button" onclick={() => (ask = null)}>Don't Trust</button>
          <button class="button primary" type="button" onclick={() => connect(ask.fingerprint)}>Trust and Connect</button>
        </div>
      </div>
    {/if}
    <div class="field"><label for="t-user">User</label><input id="t-user" bind:value={username} autocapitalize="off" autocomplete="off" required></div>
    <div class="seg" role="group" aria-label="Sign in with">
      <button type="button" class:on={method === 'password'} aria-pressed={method === 'password'} onclick={() => (method = 'password')}>Password</button>
      <button type="button" class:on={method === 'key'} aria-pressed={method === 'key'} onclick={() => (method = 'key')}>Private Key</button>
    </div>
    {#if method === 'password'}
      <div class="field"><label for="t-pass">Password</label><PasswordInput id="t-pass" bind:value={password} autocomplete="off" /></div>
    {:else}
      <div class="field"><label for="t-key">Private Key</label><textarea id="t-key" rows="6" bind:value={key} placeholder="-----BEGIN OPENSSH PRIVATE KEY-----" spellcheck="false"></textarea></div>
      <div class="field"><label for="t-phrase">Passphrase (If It Has One)</label><PasswordInput id="t-phrase" bind:value={passphrase} autocomplete="off" /></div>
    {/if}
    <span class="muted small">Nothing you type here is kept. It goes to the server only to sign in.</span>
    {#if error}<p class="error" role="alert">{error}</p>{/if}
    <div><button class="button primary">Connect</button></div>
  </form>
{:else if stage === 'connecting'}
  <p class="muted">Connecting…</p>
{:else if stage === 'ended'}
  <p>The session ended.</p>
  <div class="row"><button class="button primary" type="button" onclick={() => { close(); stage = 'form'; }}>Connect Again</button></div>
{:else if error}
  <p class="error" role="alert">{error}</p>
{/if}
<div class="screen" class:hidden={stage !== 'terminal'} bind:this={screen}></div>

<style>
  .head { display: flex; align-items: baseline; gap: 14px; flex-wrap: wrap; margin-bottom: 16px; }
  h1 { margin: 0; font-size: 22px; }
  .link { background: none; border: 0; color: var(--accent); font: inherit; cursor: pointer; padding: 0; }
  .card { display: flex; flex-direction: column; gap: 14px; max-width: 520px; padding: 24px; border: 1px solid var(--border); border-radius: 14px; background: var(--surface); }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: 13px; font-weight: 600; }
  .field input, .field textarea { padding: 10px 12px; border-radius: var(--radius); border: 1px solid var(--border-strong); background: var(--surface); color: var(--text); font-size: 15px; font-weight: 400; font-family: inherit; }
  .field textarea { font-family: ui-monospace, Menlo, monospace; font-size: 12.5px; }
  .field input { height: 44px; padding-block: 0; }
  .seg { display: inline-flex; border: 1px solid var(--border-strong); border-radius: 10px; overflow: hidden; align-self: flex-start; }
  .seg button { padding: 8px 14px; border: 0; background: transparent; color: var(--text-2); font: inherit; cursor: pointer; }
  .seg button.on { background: var(--accent-soft, var(--high)); color: var(--accent); font-weight: 600; }
  .warn { display: flex; flex-direction: column; gap: 8px; padding: 14px; border: 1px solid var(--asleep, #c80); border-radius: var(--radius); }
  .warn code { font-size: 12.5px; overflow-wrap: anywhere; }
  .row { display: flex; gap: 8px; flex-wrap: wrap; }
  .screen { height: min(70vh, 640px); padding: 10px; border-radius: 12px; background: #0b0f14; overflow: hidden; }
  .screen.hidden { display: none; }
  .small { font-size: 13px; }
</style>
