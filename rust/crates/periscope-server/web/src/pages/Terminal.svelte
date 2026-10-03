<!-- A terminal to a saved host: the server makes the SSH connection and passes
     the bytes over a WebSocket. Asks how to sign in each time (nothing is kept),
     and about a host key the first time, or when it has changed. -->
<script>
  import { Terminal } from '@xterm/xterm';
  import { FitAddon } from '@xterm/addon-fit';
  import { SearchAddon } from '@xterm/addon-search';
  import '@xterm/xterm/css/xterm.css';
  import { api } from '../lib/api.js';
  import PasswordInput from '../lib/PasswordInput.svelte';
  import Icon from '../lib/Icon.svelte';
  import { THEMES, DEFAULT_THEME } from '../lib/terminal-themes.js';
  import { chose, syncPrefs } from '../lib/appearance.svelte.js';

  // The look is a per-browser choice, like the app's per-device terminal settings.
  const remembered = (k, fallback) => { try { return localStorage.getItem(k) ?? fallback; } catch { return fallback; } };
  const remember = (k, v) => { try { localStorage.setItem(k, String(v)); } catch { /* private window */ } };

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
  let search = null;
  let wrap;
  let fontSize = $state(Math.min(28, Math.max(8, Number(remembered('terminal.font', '14')) || 14)));
  let themeKey = $state(THEMES[remembered('terminal.theme', DEFAULT_THEME)] ? remembered('terminal.theme', DEFAULT_THEME) : DEFAULT_THEME);
  let finding = $state(false);
  let query = $state('');
  let note = $state('');
  // Ctrl and Alt on the key row: off, for the next key, or until tapped again.
  let ctrl = $state('off');
  let alt = $state('off');
  const coarse = typeof matchMedia === 'function' && matchMedia('(pointer: coarse)').matches;

  // The app's choice of colors, if it chose later than this browser did.
  $effect(() => {
    syncPrefs().then(() => {
      const k = remembered('terminal.theme', DEFAULT_THEME);
      if (THEMES[k] && k !== themeKey) { themeKey = k; if (term) term.options.theme = THEMES[k].theme; }
    });
  });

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

  const enc = new TextEncoder();
  const send = (d) => socket?.readyState === 1 && socket.send(enc.encode(d));

  // What's typed goes through the key row's Ctrl and Alt first.
  function typed(d) {
    let out = d;
    if (ctrl !== 'off' && d.length === 1) {
      const c = d.toUpperCase().charCodeAt(0);
      if (c >= 64 && c <= 95) out = String.fromCharCode(c - 64);
      else if (d === ' ') out = '\0';
    }
    if (alt !== 'off') out = `\x1b${out}`;
    if (ctrl === 'once') ctrl = 'off';
    if (alt === 'once') alt = 'off';
    send(out);
  }
  const latch = (v) => (v === 'off' ? 'once' : v === 'once' ? 'locked' : 'off');
  // Arrow and paging keys in the form the shell asked for (cursor keys can be "application" mode).
  const cursor = (c) => `${term?.modes.applicationCursorKeysMode ? '\x1bO' : '\x1b['}${c}`;
  const keys = [
    ['Esc', () => '\x1b'], ['Tab', () => '\t'],
    ['↑', () => cursor('A')], ['↓', () => cursor('B')], ['←', () => cursor('D')], ['→', () => cursor('C')],
    ['Home', () => cursor('H')], ['End', () => cursor('F')], ['PgUp', () => '\x1b[5~'], ['PgDn', () => '\x1b[6~'],
    ['|', () => '|'], ['~', () => '~'], ['/', () => '/'], ['-', () => '-'],
  ];
  function press(make) {
    typed(make());
    term?.focus();
  }

  function setFont(delta) {
    fontSize = Math.min(28, Math.max(8, fontSize + delta));
    remember('terminal.font', fontSize);
    if (term) { term.options.fontSize = fontSize; fit?.fit(); sendSize(); }
  }
  function setTheme(key) {
    themeKey = key;
    remember('terminal.theme', key);
    chose('terminal_theme');
    if (term) term.options.theme = THEMES[key].theme;
  }
  function sendSize() {
    if (socket?.readyState === 1 && term) socket.send(JSON.stringify({ type: 'resize', cols: term.cols, rows: term.rows }));
  }
  const say = (m) => { note = m; setTimeout(() => { if (note === m) note = ''; }, 2500); };
  async function copy() {
    const t = term?.getSelection();
    if (!t) return say('Select some text first.');
    try { await navigator.clipboard.writeText(t); say('Copied.'); } catch { say("The browser wouldn't copy. Use Ctrl+Shift+C."); }
  }
  async function paste() {
    try { term?.paste(await navigator.clipboard.readText()); } catch { say("The browser wouldn't paste. Use Ctrl+Shift+V."); }
    term?.focus();
  }
  const find = (back = false) => {
    if (!query) return;
    const opts = { incremental: false, decorations: { matchBackground: '#ffe08a', activeMatchBackground: '#ffb347', matchOverviewRuler: '#ffe08a', activeMatchOverviewRuler: '#ffb347' } };
    back ? search?.findPrevious(query, opts) : search?.findNext(query, opts);
  };
  function closeFind() {
    finding = false;
    search?.clearDecorations();
    term?.focus();
  }
  function fullscreen() {
    if (document.fullscreenElement) document.exitFullscreen();
    else wrap?.requestFullscreen?.().then(() => setTimeout(() => { fit?.fit(); sendSize(); }, 200)).catch(() => say("This browser won't go full screen here."));
  }

  function startTerminal() {
    term = new Terminal({ cursorBlink: true, fontFamily: 'ui-monospace, SFMono-Regular, Menlo, Consolas, monospace', fontSize, scrollback: 5000, allowProposedApi: true, theme: THEMES[themeKey].theme });
    fit = new FitAddon();
    search = new SearchAddon();
    term.loadAddon(fit);
    term.loadAddon(search);
    term.open(screen);
    fit.fit();
    term.onData((d) => typed(d));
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
<div class="wrap" class:hidden={stage !== 'terminal'} bind:this={wrap} style="--term-bg: {THEMES[themeKey].theme.background}">
  <div class="tools" role="toolbar" aria-label="Terminal">
    <button type="button" class="tool" title="Find" aria-label="Find" onclick={() => { finding = !finding; if (!finding) closeFind(); }}><Icon name="search" size={18} /></button>
    <button type="button" class="tool" title="Smaller text" aria-label="Smaller text" onclick={() => setFont(-1)}>A−</button>
    <button type="button" class="tool" title="Larger text" aria-label="Larger text" onclick={() => setFont(1)}>A+</button>
    <select class="tool theme" aria-label="Color scheme" value={themeKey} onchange={(e) => setTheme(e.currentTarget.value)}>
      {#each Object.entries(THEMES) as [k, t] (k)}<option value={k}>{t.name}</option>{/each}
    </select>
    <button type="button" class="tool" title="Copy the selection" aria-label="Copy" onclick={copy}><Icon name="clipboard" size={18} /></button>
    <button type="button" class="tool" title="Paste" aria-label="Paste" onclick={paste}>Paste</button>
    <button type="button" class="tool" title="Clear the screen" aria-label="Clear" onclick={() => { term?.clear(); term?.focus(); }}>Clear</button>
    <button type="button" class="tool" title="Full screen" aria-label="Full screen" onclick={fullscreen}><Icon name="fullscreen" size={18} /></button>
    {#if note}<span class="note" role="status">{note}</span>{/if}
  </div>
  {#if finding}
    <div class="find">
      <input type="search" placeholder="Find in the terminal" bind:value={query} oninput={() => find()} aria-label="Find"
        onkeydown={(e) => { if (e.key === 'Enter') find(e.shiftKey); if (e.key === 'Escape') closeFind(); }}>
      <button type="button" class="tool" aria-label="Previous match" onclick={() => find(true)}>↑</button>
      <button type="button" class="tool" aria-label="Next match" onclick={() => find()}>↓</button>
      <button type="button" class="tool" aria-label="Close find" onclick={closeFind}><Icon name="close" size={16} /></button>
    </div>
  {/if}
  <div class="screen" bind:this={screen}></div>
  {#if coarse}
    <div class="keys" role="toolbar" aria-label="Extra keys">
      <button type="button" class="key" class:on={ctrl !== 'off'} class:locked={ctrl === 'locked'} aria-pressed={ctrl !== 'off'} onclick={() => { ctrl = latch(ctrl); }}>Ctrl</button>
      <button type="button" class="key" class:on={alt !== 'off'} class:locked={alt === 'locked'} aria-pressed={alt !== 'off'} onclick={() => { alt = latch(alt); }}>Alt</button>
      {#each keys as [label, make] (label)}<button type="button" class="key" onclick={() => press(make)}>{label}</button>{/each}
    </div>
  {/if}
</div>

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
  .wrap { display: flex; flex-direction: column; gap: 8px; border-radius: 12px; }
  .wrap:fullscreen { padding: 8px; background: var(--term-bg); height: 100%; }
  .wrap.hidden { display: none; }
  .tools { display: flex; align-items: center; gap: 6px; flex-wrap: wrap; }
  .tool { height: 34px; min-width: 34px; padding: 0 10px; display: inline-flex; align-items: center; justify-content: center; gap: 6px; border-radius: 8px; border: 1px solid var(--border-strong);
    background: var(--raised); color: var(--text); font: inherit; font-size: 13px; font-weight: 600; cursor: pointer; }
  .tool:hover { border-color: var(--border-hover); }
  .theme { padding-right: 4px; }
  .note { font-size: 13px; color: var(--text-2); margin-left: 6px; }
  .find { display: flex; gap: 6px; }
  .find input { flex: 1; min-width: 0; height: 34px; padding: 0 10px; border-radius: 8px; border: 1px solid var(--border-strong); background: var(--surface); color: var(--text); font: inherit; font-size: 14px; }
  .screen { height: min(70vh, 640px); padding: 10px; border-radius: 12px; background: var(--term-bg); overflow: hidden; }
  .wrap:fullscreen .screen { flex: 1; height: auto; min-height: 0; }
  /* On a phone the page's bottom bar and the key row have to fit under it. */
  @media (max-width: 720px) { .screen { height: calc(100dvh - 400px); min-height: 200px; } }
  .keys { display: flex; gap: 6px; overflow-x: auto; padding-bottom: 4px; scrollbar-width: none; }
  .key { flex: none; min-width: 44px; height: 40px; padding: 0 12px; border-radius: 8px; border: 1px solid var(--border-strong); background: var(--raised); color: var(--text); font: inherit; font-size: 14px; font-weight: 600; cursor: pointer; touch-action: manipulation; }
  .key.on { background: var(--accent-muted); border-color: var(--accent); color: var(--accent); }
  .key.locked { background: var(--accent); color: var(--on-accent); }
  .small { font-size: 13px; }
</style>
