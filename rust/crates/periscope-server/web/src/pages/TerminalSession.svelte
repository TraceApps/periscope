<!-- One terminal session to a saved host (Terminal.svelte holds several as tabs):
     the server makes the SSH connection and passes the bytes over a WebSocket.
     Asks how to sign in, and about a host key the first time, or when it has
     changed. Once in: find, text size, colors, copy and paste, the host's files
     and its power menu, over the same connection. -->
<script>
  import { Terminal } from '@xterm/xterm';
  import { FitAddon } from '@xterm/addon-fit';
  import { SearchAddon } from '@xterm/addon-search';
  import '@xterm/xterm/css/xterm.css';
  import { api } from '../lib/api.js';
  import PasswordInput from '../lib/PasswordInput.svelte';
  import Icon from '../lib/Icon.svelte';
  import Modal from '../lib/Modal.svelte';
  import FileBrowser from '../lib/FileBrowser.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import WakeFlow from '../lib/WakeFlow.svelte';
  import { toast } from '../lib/toast.svelte.js';
  import { THEMES, DEFAULT_THEME } from '../lib/terminal-themes.js';
  import { chose, syncPrefs } from '../lib/appearance.svelte.js';
  import { readKeyFile } from '../lib/keyfile.js';

  // Whether a sign-in prompt asks for a one-time code rather than a password
  // (the app's isCodePrompt): shown as typed, with the browser's code autofill.
  const isCodePrompt = (p) => /code|otp|token|verification|one-time|2fa|passcode|pin\b/i.test(p);

  // The look is a per-browser choice, like the app's per-device terminal settings.
  const remembered = (k, fallback) => { try { return localStorage.getItem(k) ?? fallback; } catch { return fallback; } };
  const remember = (k, v) => { try { localStorage.setItem(k, String(v)); } catch { /* private window */ } };

  // creds: what was typed for this host earlier in this page (kept only in its
  // memory, to open another session without asking again).
  let { hostId: id, active = true, creds = null, onTitle = () => {}, onState = () => {}, onSignedIn = () => {} } = $props();
  let host = $state(null);
  // form, connecting, prompts (the host's own sign-in questions), terminal or ended.
  let stage = $state('form');
  // A dropped session signing in again by itself, as the desktop page does
  // (the app's Reconnect Automatically): up to three tries, with what was typed.
  let reconnecting = $state(false);
  let attempts = $state(0);
  let retryTimer = null;
  let readyAt = 0;
  // The sign-in that worked, kept in this tab's memory for reconnecting.
  let kept = null;
  $effect(() => { onState(reconnecting ? 'connecting' : stage); });
  let method = $state('password');
  let username = $state('');
  let password = $state('');
  let key = $state('');
  let passphrase = $state('');
  let error = $state('');
  // What the host asks during sign-in (keyboard-interactive: a verification
  // code, say), and the answers typed.
  let prompts = $state(null);
  let answers = $state([]);
  let keyFile = $state();
  // Waking the host after it didn't answer, as the app's Wake and Connect.
  let waking = $state(false);
  let ask = $state(null);
  let screen;
  let socket = null;
  let term = null;
  let fit = null;
  let search = null;
  let wrap;
  let onResize = null;
  let fontSize = $state(Math.min(28, Math.max(8, Number(remembered('terminal.font', '14')) || 14)));
  let themeKey = $state(THEMES[remembered('terminal.theme', DEFAULT_THEME)] ? remembered('terminal.theme', DEFAULT_THEME) : DEFAULT_THEME);
  // Once in: the session's name for the server (files and power go through it),
  // and what the machine can be asked to do.
  let session = $state('');
  let actions = $state([]);
  let filesOpen = $state(false);
  let powerOpen = $state(false);
  let finding = $state(false);
  let query = $state('');
  let note = $state('');
  // Ctrl and Alt on the key row: off, for the next key, or until tapped again.
  let ctrl = $state('off');
  let alt = $state('off');
  const coarse = typeof matchMedia === 'function' && matchMedia('(pointer: coarse)').matches;

  // Shown again after another tab: fitted to the space, and given the keys.
  $effect(() => {
    if (active && term) queueMicrotask(() => { fit?.fit(); sendSize(); term?.focus(); });
  });

  // The app's choice of colors, if it chose later than this browser did.
  $effect(() => {
    syncPrefs().then(() => {
      const k = remembered('terminal.theme', DEFAULT_THEME);
      if (THEMES[k] && k !== themeKey) { themeKey = k; if (term) term.options.theme = THEMES[k].theme; }
    });
  });

  $effect(() => {
    let gone = false;
    api('GET', `/hosts/${id}`).then((r) => {
      // The tab was closed while this was on its way: nothing to connect.
      if (gone) return;
      host = r;
      if (host) {
        username = host.username;
        onTitle(host.label);
        if (creds && stage === 'form') {
          ({ username, method, password, key, passphrase } = { passphrase: '', key: '', password: '', ...creds });
          connect(null);
        }
      } else {
        error = 'No such host.';
      }
    }).catch((e) => { if (!gone) error = e.message; });
    return () => { gone = true; close(); };
  });

  function close() {
    clearTimeout(retryTimer);
    reconnecting = false;
    if (onResize) window.removeEventListener('resize', onResize);
    onResize = null;
    session = '';
    filesOpen = false;
    try { socket?.close(); } catch {}
    socket = null;
    term?.dispose();
    term = null;
  }

  // [retry]: signing in again after the connection dropped; the terminal stays
  // up, with a note, until it's back.
  function connect(trust, retry = false) {
    error = '';
    ask = null;
    prompts = null;
    if (!retry) {
      clearTimeout(retryTimer);
      reconnecting = false;
      attempts = 0;
      stage = 'connecting';
    }
    const proto = location.protocol === 'https:' ? 'wss' : 'ws';
    const mine = new WebSocket(`${proto}://${location.host}/api/hosts/${id}/terminal`);
    socket = mine;
    socket.binaryType = 'arraybuffer';
    // The shell ended on its own (exit): nothing to reconnect.
    let exited = false;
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
          session = m.session ?? '';
          actions = m.power ?? [];
          kept = { username, method, password, key, passphrase };
          onSignedIn(kept);
          prompts = null;
          readyAt = Date.now();
          if (reconnecting) { reconnecting = false; say('Reconnected.'); }
          stage = 'terminal';
          // Back after a drop: the same terminal, its scrollback kept.
          if (term) { password = ''; key = ''; passphrase = ''; queueMicrotask(() => { fit?.fit(); sendSize(); if (active) term?.focus(); }); }
          else queueMicrotask(startTerminal);
        } else if (m.type === 'prompts') {
          prompts = m;
          answers = m.prompts.map(() => '');
          stage = 'prompts';
          queueMicrotask(() => document.getElementById(`t-q-${id}-0`)?.focus());
        } else if (m.type === 'hostkey') {
          ask = m;
          reconnecting = false;
          stage = 'form';
        } else if (m.type === 'error') {
          // Still out of reach while reconnecting: the next try may find it.
          if (reconnecting && m.network) return;
          error = m.error;
          reconnecting = false;
          stage = stage === 'terminal' ? 'ended' : 'form';
        } else if (m.type === 'closed') {
          exited = m.clean !== false;
          if (exited) stage = 'ended';
        }
      } else if (term) {
        term.write(new Uint8Array(e.data));
      }
    };
    socket.onclose = () => {
      if (mine !== socket) return;
      if (stage === 'terminal' && !exited) reconnect();
      else if (stage === 'terminal') stage = 'ended';
      else if (stage === 'connecting' || stage === 'prompts') { prompts = null; stage = 'form'; error ||= 'The connection closed.'; }
    };
  }

  // The connection dropped (not an exit): sign in again, three times at most,
  // further apart each time. A session that stays up half a minute starts the
  // count again, as in the app; one that drops at once doesn't loop forever.
  function reconnect() {
    if (readyAt && Date.now() - readyAt > 30000) attempts = 0;
    readyAt = 0;
    session = '';
    filesOpen = false;
    if (!kept || attempts >= 3) {
      reconnecting = false;
      stage = 'ended';
      error ||= 'The connection was lost.';
      return;
    }
    attempts++;
    reconnecting = true;
    clearTimeout(retryTimer);
    retryTimer = setTimeout(() => {
      ({ username, method, password, key, passphrase } = kept);
      connect(null, true);
    }, 1500 * attempts);
  }

  // Reconnect, from the ended session: with what was typed, else the form.
  function again() {
    close();
    const c = kept ?? creds;
    if (c) {
      ({ username, method, password, key, passphrase } = { passphrase: '', key: '', password: '', ...c });
      connect(null);
    } else stage = 'form';
  }

  function answer(e) {
    e.preventDefault();
    if (socket?.readyState !== 1) return;
    socket.send(JSON.stringify({ type: 'answers', answers }));
    prompts = null;
    stage = 'connecting';
  }

  function cancelPrompts() {
    try { socket?.send(JSON.stringify({ type: 'answers', answers: null })); } catch {}
    reconnecting = false;
    prompts = null;
    stage = 'form';
    // Its close is this page's doing, not a dropped connection.
    const s = socket;
    socket = null;
    try { s?.close(); } catch {}
  }

  async function chooseKey(e) {
    const file = e.currentTarget.files?.[0];
    e.currentTarget.value = '';
    try {
      const text = await readKeyFile(file);
      if (text) key = text;
    } catch (err) {
      toast(err.message, { error: true });
    }
  }

  // Ctrl+Shift+F finds, as in the app and desktop terminals (Ctrl+F is the shell's).
  const isFindKey = (e) => e.ctrlKey && e.shiftKey && !e.altKey && !e.metaKey && e.code === 'KeyF';
  function findKey(e) {
    if (e.type !== 'keydown' || !isFindKey(e)) return;
    e.preventDefault();
    openFind();
  }
  function openFind() {
    finding = true;
    queueMicrotask(() => {
      const input = wrap?.querySelector('.find input');
      input?.focus();
      input?.select();
      if (query) find();
    });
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
  // A short note: the page's toast, or beside the tools in full screen,
  // where the toast (outside the terminal) can't be seen.
  const say = (m, error = false) => {
    if (!document.fullscreenElement) return toast(m, { error });
    note = m;
    setTimeout(() => { if (note === m) note = ''; }, 2500);
  };
  async function copy() {
    const t = term?.getSelection();
    if (!t) return say('Select some text first.');
    try { await navigator.clipboard.writeText(t); say('Copied.'); } catch { say("The browser wouldn't copy. Use Ctrl+Shift+C.", true); }
  }
  async function paste() {
    try { term?.paste(await navigator.clipboard.readText()); } catch { say("The browser wouldn't paste. Use Ctrl+Shift+V.", true); }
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

  let powerAsk = $state(null);
  let powerNeeds = $state(false);
  let powerWrong = $state(false);
  let powerPassword = $state('');
  let powerNote = $state('');
  let powerBusy = $state(false);

  async function runPower(close) {
    powerBusy = true;
    powerNote = '';
    try {
      const r = await api('POST', `/terminal/${session}/power`, { action: powerAsk.a, password: powerNeeds ? powerPassword : '' });
      if (r.result === 'done') {
        const verb = { sleep: 'is going to sleep', restart: 'is restarting', shutdown: 'is shutting down' }[powerAsk.a];
        say(`${host?.label} ${verb}.`);
        powerBusy = false;
        powerNeeds = false;
        powerWrong = false;
        powerPassword = '';
        close();
        return;
      }
      if (r.result === 'password' || r.result === 'wrong_password') {
        powerWrong = r.result === 'wrong_password';
        powerNeeds = true;
        powerPassword = '';
      } else {
        powerWrong = false;
        powerNote = r.message || `${host?.label} wouldn't do that.`;
      }
    } catch (e) {
      powerNote = e.message;
    }
    powerBusy = false;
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
    // Left to the page (findKey below), not sent to the shell.
    term.attachCustomKeyEventHandler((e) => !isFindKey(e));
    const resize = () => {
      fit?.fit();
      if (socket?.readyState === 1 && term) socket.send(JSON.stringify({ type: 'resize', cols: term.cols, rows: term.rows }));
    };
    resize();
    term.focus();
    onResize = resize;
    window.addEventListener('resize', resize);
    // Dropped keys: the password and key are gone from the page once in.
    password = '';
    key = '';
    passphrase = '';
  }
</script>

{#if host && stage !== 'terminal'}
  <p class="where muted">{host.username ? `${host.username}@` : ''}{host.address}{host.port !== 22 ? `:${host.port}` : ''}</p>
{/if}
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
    <div class="field"><label for="t-user">Username</label><input id="t-user" bind:value={username} autocapitalize="off" autocomplete="username" required></div>
    <div class="seg" role="group" aria-label="Sign in with">
      <button type="button" class:on={method === 'password'} aria-pressed={method === 'password'} onclick={() => (method = 'password')}>Password</button>
      <button type="button" class:on={method === 'key'} aria-pressed={method === 'key'} onclick={() => (method = 'key')}>Private Key</button>
    </div>
    {#if method === 'password'}
      <div class="field"><label for="t-pass">Password</label><PasswordInput id="t-pass" bind:value={password} autocomplete="current-password" /></div>
    {:else}
      <div class="field">
        <label for="t-key">Private Key</label>
        <textarea id="t-key" rows="6" bind:value={key} placeholder="-----BEGIN OPENSSH PRIVATE KEY-----" spellcheck="false" autocomplete="off"></textarea>
        <input class="hidden-file" type="file" bind:this={keyFile} onchange={chooseKey} tabindex="-1" aria-hidden="true">
        <button class="button key-file" type="button" onclick={() => keyFile?.click()}><Icon name="upload-file" size={18} />Choose Key File</button>
      </div>
      <div class="field"><label for="t-phrase">Passphrase (If It Has One)</label><PasswordInput id="t-phrase" bind:value={passphrase} autocomplete="off" /></div>
    {/if}
    <span class="muted small">Nothing you type here is saved. It goes to the server only to sign in, and this page keeps it only to open more sessions to this host until you leave.</span>
    {#if error}<p class="error" role="alert">{error}</p>{/if}
    <div class="row"><button class="button primary">Connect</button>{#if error && host?.mine && host.options?.mac}<button class="button" type="button" onclick={() => (waking = true)}><Icon name="bolt" size={16} />Wake and Connect</button>{/if}</div>
  </form>
{:else if stage === 'prompts' && prompts}
  <!-- The host's own questions (keyboard-interactive), as the app's sign-in dialog. -->
  <form class="card" onsubmit={answer}>
    <b>{prompts.name?.trim() || `Sign In to ${host?.label ?? 'the Host'}`}</b>
    {#if prompts.instructions?.trim()}<p class="muted instructions">{prompts.instructions.trim()}</p>{/if}
    {#each prompts.prompts as p, i (i)}
      {@const code = isCodePrompt(p.prompt)}
      {@const label = p.prompt.trim().replace(/:\s*$/, '') || 'Answer'}
      <div class="field">
        <label for={`t-q-${id}-${i}`}>{label}</label>
        {#if p.echo || code}
          <input id={`t-q-${id}-${i}`} bind:value={answers[i]} autocapitalize="off" spellcheck="false"
            autocomplete={code ? 'one-time-code' : 'off'} inputmode={code ? 'numeric' : undefined}>
        {:else}
          <PasswordInput id={`t-q-${id}-${i}`} bind:value={answers[i]} autocomplete="current-password" />
        {/if}
      </div>
    {/each}
    <div class="row"><button class="button text" type="button" onclick={cancelPrompts}>Cancel</button><button class="button primary">Continue</button></div>
  </form>
{:else if stage === 'connecting'}
  <Spinner label="Connecting…" />
{:else if stage === 'ended'}
  <p class:error={!!error} role={error ? 'alert' : undefined}>{error || 'The session ended.'}</p>
  <div class="row"><button class="button primary" type="button" onclick={again}>Reconnect</button></div>
{:else if error}
  <p class="error" role="alert">{error}</p>
{/if}
<!-- svelte-ignore a11y_no_static_element_interactions -->
<div class="wrap" class:hidden={stage !== 'terminal'} bind:this={wrap} style="--term-bg: {THEMES[themeKey].theme.background}" onkeydown={findKey}>
  <div class="tools" role="toolbar" aria-label="Terminal">
    <button type="button" class="tool" title="Find (Ctrl+Shift+F)" aria-label="Find" aria-keyshortcuts="Control+Shift+F" onclick={() => { if (finding) closeFind(); else openFind(); }}><Icon name="search" size={18} /></button>
    <button type="button" class="tool" title="Smaller Text" aria-label="Smaller Text" onclick={() => setFont(-1)}>A−</button>
    <button type="button" class="tool" title="Larger Text" aria-label="Larger Text" onclick={() => setFont(1)}>A+</button>
    <select class="tool theme" aria-label="Color Scheme" value={themeKey} onchange={(e) => setTheme(e.currentTarget.value)}>
      {#each Object.entries(THEMES) as [k, t] (k)}<option value={k}>{t.name}</option>{/each}
    </select>
    <button type="button" class="tool" title="Copy Selection" aria-label="Copy" onclick={copy}><Icon name="clipboard" size={18} /></button>
    <button type="button" class="tool" title="Paste" aria-label="Paste" onclick={paste}>Paste</button>
    <button type="button" class="tool" title="Clear Screen" aria-label="Clear" onclick={() => { term?.clear(); term?.focus(); }}>Clear</button>
    <button type="button" class="tool" title="Full Screen" aria-label="Full Screen" onclick={fullscreen}><Icon name="fullscreen" size={18} /></button>
    {#if session}
      <button type="button" class="tool" class:on={filesOpen} aria-pressed={filesOpen} title="Browse and Send Files" aria-label="Files" onclick={() => { filesOpen = !filesOpen; }}><Icon name="folder" size={18} />Files</button>
      {#if actions.length}<button type="button" class="tool" title="Sleep, Restart or Shut Down" aria-label="Power" onclick={() => { powerOpen = true; }}><Icon name="power" size={18} />Power</button>{/if}
    {/if}
    {#if note}<span class="note" role="status">{note}</span>{/if}
  </div>
  {#if reconnecting}<div class="reconnecting" role="status"><span class="spinner small" aria-hidden="true"></span>Connection lost. Reconnecting ({attempts} of 3)…</div>{/if}
  {#if finding}
    <div class="find">
      <input type="search" placeholder="Find in Terminal" bind:value={query} oninput={() => find()} aria-label="Find"
        onkeydown={(e) => { if (e.key === 'Enter') find(e.shiftKey); if (e.key === 'Escape') closeFind(); }}>
      <button type="button" class="tool" aria-label="Previous Match" onclick={() => find(true)}>↑</button>
      <button type="button" class="tool" aria-label="Next Match" onclick={() => find()}>↓</button>
      <button type="button" class="tool" aria-label="Close Find" onclick={closeFind}><Icon name="close" size={16} /></button>
    </div>
  {/if}
  <div class="screen" bind:this={screen}></div>
  {#if filesOpen && session}
    <div class="files"><FileBrowser id={0} name={host?.label ?? 'this host'} base={`/terminal/${session}/files`} openNow /></div>
  {/if}
  {#if coarse}
    <div class="keys" role="toolbar" aria-label="Extra Keys">
      <button type="button" class="key" class:on={ctrl !== 'off'} class:locked={ctrl === 'locked'} aria-pressed={ctrl !== 'off'} onclick={() => { ctrl = latch(ctrl); }}>Ctrl</button>
      <button type="button" class="key" class:on={alt !== 'off'} class:locked={alt === 'locked'} aria-pressed={alt !== 'off'} onclick={() => { alt = latch(alt); }}>Alt</button>
      {#each keys as [label, make] (label)}<button type="button" class="key" onclick={() => press(make)}>{label}</button>{/each}
    </div>
  {/if}
</div>

{#if powerOpen}
  <Modal title="Power" onClose={() => { powerOpen = false; powerAsk = null; powerNote = ''; powerPassword = ''; powerBusy = false; powerNeeds = false; powerWrong = false; }}>
    {#snippet children(close)}
      {#if powerAsk}
        <p>{powerAsk.verb} <b>{host?.label}</b>? Your sessions to it will end.</p>
        {#if powerNeeds}
          <div class="field">
            <label for="p-pass">{powerWrong ? 'That password was refused. Try again' : `Password for ${username} (the machine asks for it to ${powerAsk.verb.toLowerCase()} it)`}</label>
            <PasswordInput id="p-pass" bind:value={powerPassword} autocomplete="off" />
          </div>
        {/if}
        {#if powerNote}<p class="error" role="alert">{powerNote}</p>{/if}
        <div class="row">
          <button class="button text" type="button" onclick={() => { powerAsk = null; powerNeeds = false; powerNote = ''; }} disabled={powerBusy}>Back</button>
          <button class="button {powerAsk.a === 'sleep' ? 'primary' : 'danger'}" type="button" onclick={() => runPower(close)} disabled={powerBusy || (powerNeeds && !powerPassword)}>{powerBusy ? 'Working…' : powerAsk.verb}</button>
        </div>
      {:else}
        <p class="muted">Over this session's connection, as {username}. The machine needs to be set up to allow it (an administrator, or passwordless sudo, or the password asked for next).</p>
        <div class="power">
          {#each [['sleep', 'Sleep', 'Sleep'], ['restart', 'Restart', 'Restart'], ['shutdown', 'Shut Down', 'Shut down']] as [a, label, verb] (a)}
            {#if actions.includes(a)}<button class="button" type="button" onclick={() => { powerAsk = { a, verb: label }; }}>{label}</button>{/if}
          {/each}
        </div>
      {/if}
    {/snippet}
  </Modal>
{/if}

{#if waking}
  <WakeFlow {host} mode="connect" ask={false} onDone={(r) => { waking = false; if (r === 'up' || r === 'anyway') connect(null); }} />
{/if}

<style>
  .card { display: flex; flex-direction: column; gap: 14px; max-width: 520px; padding: 24px; border: 1px solid var(--border); border-radius: 14px; background: var(--surface); }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: 13px; font-weight: 600; }
  .field textarea { font-family: var(--mono); font-size: 12.5px; }
  .seg { display: inline-flex; border: 1px solid var(--border-strong); border-radius: 10px; overflow: hidden; align-self: flex-start; }
  .seg button { padding: 8px 14px; border: 0; background: transparent; color: var(--text-2); font: inherit; cursor: pointer; }
  .seg button.on { background: var(--accent-soft, var(--high)); color: var(--accent); font-weight: 600; }
  .warn { display: flex; flex-direction: column; gap: 8px; padding: 14px; border: 1px solid var(--asleep, #c80); border-radius: var(--radius); }
  .warn code { font-size: 12.5px; overflow-wrap: anywhere; }
  .row { display: flex; gap: 8px; flex-wrap: wrap; }
  .where { margin: 0 0 12px; font-size: 14px; }
  .files { min-width: 0; }
  .power { display: flex; gap: 8px; flex-wrap: wrap; }
  .tool.on { background: var(--accent-muted); border-color: var(--accent); color: var(--accent); }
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
  @media (max-width: 720px) { .screen { height: calc(100dvh - 480px); min-height: 200px; } }
  .keys { display: flex; gap: 6px; overflow-x: auto; padding-bottom: 4px; scrollbar-width: none; }
  .key { flex: none; min-width: 44px; height: 40px; padding: 0 12px; border-radius: 8px; border: 1px solid var(--border-strong); background: var(--raised); color: var(--text); font: inherit; font-size: 14px; font-weight: 600; cursor: pointer; touch-action: manipulation; }
  .key.on { background: var(--accent-muted); border-color: var(--accent); color: var(--accent); }
  .key.locked { background: var(--accent); color: var(--on-accent); }
  .small { font-size: 13px; }
  .key-file { align-self: flex-start; }
  .hidden-file { display: none; }
  .instructions { margin: 0; font-size: 14px; white-space: pre-line; }
  .reconnecting { display: flex; align-items: center; gap: 10px; padding: 8px 12px; border-radius: 10px; border: 1px solid var(--border-strong); background: var(--raised); color: var(--text-2); font-size: 14px; }
</style>
