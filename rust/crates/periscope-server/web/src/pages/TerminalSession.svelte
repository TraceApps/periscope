<!-- One terminal session to a saved host (Terminal.svelte holds several as tabs):
     the server makes the SSH connection and passes the bytes over a WebSocket.
     Asks how to sign in, and about a host key the first time, or when it has
     changed. Once in: find, text size, colors, copy and paste, the host's files
     and its power menu, over the same connection. -->
<script>
  import Select from '../lib/Select.svelte';
  import { Terminal } from '@xterm/xterm';
  import { FitAddon } from '@xterm/addon-fit';
  import { SearchAddon } from '@xterm/addon-search';
  import '@xterm/xterm/css/xterm.css';
  import { api } from '../lib/api.js';
  import PasswordInput from '../lib/PasswordInput.svelte';
  import Icon from '../lib/Icon.svelte';
  import Modal from '../lib/Modal.svelte';
  import PowerTiles from '../lib/PowerTiles.svelte';
  import FileBrowser from '../lib/FileBrowser.svelte';
  import SessionState from '../lib/SessionState.svelte';
  import Reconnecting from '../lib/Reconnecting.svelte';
  import { t } from '../lib/i18n.js';
  import { describeNetworkError, mayBeAsleep } from '../lib/net-errors.js';
  import { folderFromOsc7 } from '../lib/terminal-folder.js';
  import { withModifiers, terminalShortcut } from '../lib/term-keys.js';
  import { secondPassword } from '../lib/second-password.js';
  import { menuKeys } from '../lib/menu-keys.js';
  import SnippetsDialog from '../lib/SnippetsDialog.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import { snapshot } from '../lib/term-preview.js';
  import { savePreview } from '../lib/term-preview-store.js';
  import WakeFlow from '../lib/WakeFlow.svelte';
  import { toast } from '../lib/toast.svelte.js';
  import { THEMES, themeFor, pageAccent } from '../lib/terminal-themes.js';
  import { syncPrefs, appearance } from '../lib/appearance.svelte.js';
  import { terminalPrefs, setTerminalFont, setTerminalTheme, reloadTerminalTheme } from '../lib/terminal-prefs.svelte.js';
  import SshSignIn from '../lib/SshSignIn.svelte';
  import SshPrompts from '../lib/SshPrompts.svelte';

  // creds: what was typed for this host earlier in this page (kept only in its
  // memory, to open another session without asking again).
  let { hostId: id, active = true, creds = null, onTitle = () => {}, onState = () => {}, onSignedIn = () => {}, onBack = null } = $props();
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
  const second = secondPassword();
  $effect(() => { onState(reconnecting ? 'connecting' : stage); });
  let method = $state('password');
  let username = $state('');
  let password = $state('');
  let key = $state('');
  let passphrase = $state('');
  let error = $state('');
  const endpoint = $derived(host ? `${host.username ? `${host.username}@` : ''}${host.address}${host.port !== 22 ? `:${host.port}` : ''}` : '');
  // What the host asks during sign-in (keyboard-interactive: a verification
  // code, say), and the answers typed.
  let prompts = $state(null);
  let answers = $state([]);
  // Waking the host after it didn't answer, as the app's Wake and Connect.
  let waking = $state(false);
  // A failure's own words (the server's), behind Details.
  let technical = $state('');
  // Why the last reconnect try didn't get in: behind Details once the tries
  // run out, as the app's.
  let lastTry = '';
  // The end (or the last reconnect try) was the host saying nothing at all
  // (timed out, no route to it), as a sleeping one does: Wake and Connect
  // is offered beside Reconnect, first try or a drop, as the app's.
  let asleep = $state(false);
  let lastAsleep = false;
  const canWake = $derived(asleep && !!host?.mine && !!host?.options?.mac);
  // Ended with the terminal in view: woken, then the same terminal again
  // (Reconnect's way); not in yet: the sign-in, with the wake over it.
  function wakeNow() {
    if (stage === 'failed') stage = 'form';
    waking = true;
  }
  let ask = $state(null);
  let screen;
  let socket = null;
  let term = null;
  // The terminal is there (made once in, kept until this tab closes): an
  // ended session stays on screen with its output, under a bar saying so.
  let hasTerm = $state(false);
  const endedInView = $derived(stage === 'ended' && hasTerm);
  let endedDetails = $state(false);
  let fit = null;
  let search = null;
  let wrap;
  let onResize = null;
  // Text size and colors as Settings has them (terminal-prefs.svelte.js).
  let fontSize = $state(terminalPrefs.font);
  let themeKey = $state(terminalPrefs.theme);
  // Once in: the session's name for the server (files and power go through it),
  // and what the machine can be asked to do.
  let session = $state('');
  let actions = $state([]);
  let filesOpen = $state(false);
  // Where the shell is (its own report, else the server asks), for Files
  // to open there, as the app's.
  let folder = null;
  let filesAt = $state('');
  // Files stays in place once opened, hidden when closed, until the session
  // ends: its transfers go on and show again, as the viewer's Browse Files.
  let filesKept = $state(false);
  async function openFiles() {
    let at = folder;
    if (!at && session) at = (await api('GET', `/terminal/${session}/folder`).catch(() => ({}))).folder ?? null;
    filesAt = at ?? '';
    filesOpen = true;
    filesKept = true;
  }
  let powerOpen = $state(false);
  let finding = $state(false);
  // Full screen where the browser has it (not on an iPhone), and the More
  // menu that holds Find, Browse Files and Power on a phone, as the app's.
  const canFull = typeof document !== 'undefined' && !!document.fullscreenEnabled;
  let isFull = $state(false);
  let moreOpen = $state(false);
  let moreBtn = $state(null);
  let snippetsOpen = $state(false);
  // Text and Colors, open (a phone's Aa).
  let textOpen = $state(false);
  // The height the phone's keyboard leaves, so the terminal and its keys sit
  // above it rather than under it.
  let viewHeight = $state(0);
  $effect(() => {
    const vv = window.visualViewport;
    if (!vv) return;
    const changed = () => { viewHeight = Math.round(vv.height); queueMicrotask(() => { fit?.fit(); sendSize?.(); }); };
    changed();
    vv.addEventListener('resize', changed);
    return () => vv.removeEventListener('resize', changed);
  });
  $effect(() => {
    const changed = () => { isFull = !!document.fullscreenElement; };
    document.addEventListener('fullscreenchange', changed);
    return () => document.removeEventListener('fullscreenchange', changed);
  });
  $effect(() => {
    if (!moreOpen) return;
    const away = (e) => { if (!e.target?.closest?.('.more')) moreOpen = false; };
    const esc = (e) => { if (e.key === 'Escape') moreOpen = false; };
    addEventListener('pointerdown', away);
    addEventListener('keydown', esc);
    return () => { removeEventListener('pointerdown', away); removeEventListener('keydown', esc); };
  });
  let query = $state('');
  let note = $state('');
  // Ctrl and Alt on the key row: off, for the next key, or until tapped again.
  let ctrl = $state('off');
  let alt = $state('off');
  const coarse = typeof matchMedia === 'function' && matchMedia('(pointer: coarse)').matches;
  // The key row on a touch screen, unless Special Keys is off in Settings
  // (as the app's Show Key Bar); Copy and Paste go with it.
  const keyRow = $derived(coarse && terminalPrefs.specialKeys);

  // Shown again after another tab: fitted to the space, and given the keys.
  $effect(() => {
    if (active && term) queueMicrotask(() => { fit?.fit(); sendSize(); term?.focus(); });
  });

  // Changed in Settings (or another terminal) while this one is open.
  $effect(() => {
    const f = terminalPrefs.font;
    if (term && term.options.fontSize !== f) { fontSize = f; term.options.fontSize = f; fit?.fit(); sendSize(); }
  });
  $effect(() => {
    const k = terminalPrefs.theme;
    if (term && k !== themeKey) { themeKey = k; term.options.theme = themeFor(k, pageAccent()); }
  });
  // A new accent (or light and dark) while it's open: Periscope's cursor
  // follows it.
  $effect(() => {
    void appearance.accent;
    void appearance.theme;
    if (term && themeKey === 'periscope') term.options.theme = themeFor(themeKey, pageAccent());
  });

  // The app's choice of colors, if it chose later than this browser did.
  $effect(() => {
    syncPrefs().then(() => {
      reloadTerminalTheme();
      const k = terminalPrefs.theme;
      if (k !== themeKey) { themeKey = k; if (term) term.options.theme = themeFor(k, pageAccent()); }
    });
  });

  let gone = false;
  function loadHost() {
    error = '';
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
        error = t('sessionHostGone');
      }
    }).catch((e) => { if (!gone) error = e.message; });
  }
  $effect(() => {
    gone = false;
    loadHost();
    return () => { gone = true; close(); };
  });

  // The screen for the host's card: a few seconds after output stops,
  // rather than on every byte, and once more on closing (as the app's).
  let previewTimer;
  function schedulePreview() {
    clearTimeout(previewTimer);
    previewTimer = setTimeout(keepPreview, 4000);
  }
  function keepPreview() {
    clearTimeout(previewTimer);
    const b = term?.buffer?.active;
    if (!b || !id) return;
    const lines = [];
    for (let i = b.baseY; i < b.baseY + term.rows; i++) lines.push(b.getLine(i)?.translateToString(true) ?? '');
    const text = snapshot(lines);
    if (text) savePreview(id, text);
  }

  // The connection let go of, the terminal and what it shows kept: an
  // ended session can still be read, scrolled and copied from, and
  // Reconnect carries on in the same terminal.
  function drop() {
    keepPreview();
    folder = null;
    clearTimeout(retryTimer);
    reconnecting = false;
    session = '';
    filesOpen = false;
    filesKept = false;
    try { socket?.close(); } catch {}
    socket = null;
  }
  // The tab closing (or leaving for Computers): the terminal goes too.
  function close() {
    drop();
    if (onResize) window.removeEventListener('resize', onResize);
    onResize = null;
    term?.dispose();
    term = null;
    hasTerm = false;
  }
  // An ended terminal takes no typing and its cursor rests.
  $effect(() => {
    const live = stage === 'terminal';
    if (!hasTerm || !term) return;
    term.options.disableStdin = !live;
    term.options.cursorBlink = live;
    if (!live) endedDetails = false;
  });

  // [retry]: signing in again after the connection dropped; the terminal stays
  // up, with a note, until it's back.
  function connect(trust, retry = false) {
    error = '';
    asleep = false;
    ask = null;
    prompts = null;
    if (!retry) {
      clearTimeout(retryTimer);
      reconnecting = false;
      attempts = 0;
      technical = '';
      lastTry = '';
      lastAsleep = false;
      stage = 'connecting';
    }
    const proto = location.protocol === 'https:' ? 'wss' : 'ws';
    second.start();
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
          second.signedIn();
          onSignedIn(kept);
          prompts = null;
          readyAt = Date.now();
          lastTry = '';
          lastAsleep = false;
          if (asked) { asked = false; attempts = 0; }
          if (reconnecting) { reconnecting = false; say(t('sessionReconnected')); }
          stage = 'terminal';
          // Back after a drop: the same terminal, its scrollback kept.
          if (term) { password = ''; key = ''; passphrase = ''; queueMicrotask(() => { fit?.fit(); sendSize(); if (active) term?.focus(); }); }
          else queueMicrotask(startTerminal);
        } else if (m.type === 'prompts') {
          // The password a key-then-password host wants, typed once in this
          // tab: given again without asking (second-password.js).
          const again = second.answerFor(m);
          if (again) { socket.send(JSON.stringify({ type: 'answers', answers: again })); return; }
          prompts = m;
          answers = m.prompts.map(() => '');
          stage = 'prompts';
        } else if (m.type === 'hostkey') {
          ask = m;
          reconnecting = false;
          stage = 'form';
        } else if (m.type === 'error') {
          // Not reached: in plain words, as the app's, the server's own
          // behind Details.
          const plain = m.network ? describeNetworkError(m.error, host?.address ?? '', host?.port ?? 22) : null;
          // Still out of reach while reconnecting: the next try may find it.
          if (reconnecting && m.network) { lastTry = [plain, m.error].filter(Boolean).join('\n'); lastAsleep = mayBeAsleep(m.error); return; }
          error = plain ?? m.error;
          technical = plain ? m.error : '';
          asleep = !!m.network && mayBeAsleep(m.error);
          reconnecting = false;
          // Not reached: the page that says so. Refused: the sign-in, to
          // change what was typed.
          stage = stage === 'terminal' ? 'ended' : m.network ? 'failed' : 'form';
        } else if (m.type === 'power') {
          // What the machine runs, found out once in: its Power follows.
          actions = m.power ?? [];
        } else if (m.type === 'closed') {
          exited = m.clean !== false;
          if (exited) stage = 'ended';
        }
      } else if (term) {
        term.write(new Uint8Array(e.data));
        schedulePreview();
      }
    };
    socket.onclose = () => {
      if (mine !== socket) return;
      if (stage === 'terminal' && !exited) reconnect();
      else if (stage === 'terminal') stage = 'ended';
      else if (stage === 'connecting' || stage === 'prompts') { prompts = null; stage = 'failed'; error ||= t('sessionClosedByServer'); }
      // Ended, the terminal kept in view: its files and power went with the session.
      if (stage === 'ended') { session = ''; filesOpen = false; filesKept = false; }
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
    filesKept = false;
    if (!kept || attempts >= 3) {
      reconnecting = false;
      stage = 'ended';
      error ||= t('sessionConnectionLost');
      technical = lastTry;
      asleep = lastAsleep;
      return;
    }
    attempts++;
    reconnecting = true;
    clearTimeout(retryTimer);
    // 2, 4, then 8 s, as the app waits, counted down in the note.
    retryAt = Date.now() + 1000 * (1 << attempts);
    retryTimer = setTimeout(retryNow, retryAt - Date.now());
  }
  // When the next try starts (0 once it has).
  let retryAt = $state(0);
  function retryNow() {
    clearTimeout(retryTimer);
    retryAt = 0;
    ({ username, method, password, key, passphrase } = kept);
    connect(null, true);
  }
  // Cancel: given up on, with the terminal as it was.
  function stopRetrying() {
    clearTimeout(retryTimer);
    retryAt = 0;
    reconnecting = false;
    drop();
    stage = 'ended';
    error ||= t('sessionConnectionLost');
    asleep = lastAsleep;
  }

  // Reconnect was pressed: once in, a later drop gets its three tries anew.
  let asked = false;
  // Reconnect, from the ended session: with what was typed, else the form.
  // The terminal stays as it was, in sight under the reconnecting note, and
  // the new shell carries on below what's there; a fresh count of tries.
  function again() {
    drop();
    const c = kept ?? creds;
    if (!c) { stage = 'form'; return; }
    ({ username, method, password, key, passphrase } = { passphrase: '', key: '', password: '', ...c });
    if (!hasTerm) { connect(null); return; }
    technical = '';
    lastTry = '';
    lastAsleep = false;
    attempts = 1;
    asked = true;
    retryAt = 0;
    reconnecting = true;
    stage = 'terminal';
    connect(null, true);
  }

  function answer() {
    if (socket?.readyState !== 1) return;
    second.typed(prompts, answers);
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

  // Ctrl+Shift+F finds, as in the app and desktop terminals (Ctrl+F is the shell's).
  const isFindKey = (e) => terminalShortcut(e) === 'find';
  function findKey(e) {
    if (e.type !== 'keydown' || !isFindKey(e)) return;
    e.preventDefault();
    openFind();
  }
  // The terminal's own keys, kept from the shell (term-keys.js): find is
  // the page's (findKey); Ctrl+Shift+C copies what's selected, where the
  // browser would open its developer tools (Ctrl+Insert too); Ctrl+Shift+A
  // selects everything; Ctrl+Shift+V is left to the browser, whose paste
  // the terminal takes as any other.
  function ownKey(e) {
    const which = terminalShortcut(e);
    if (!which) return true;
    if (which === 'copy' || which === 'selectAll') {
      e.preventDefault();
      if (e.type === 'keydown') which === 'copy' ? copy() : term?.selectAll();
    }
    return false;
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

  // What's typed goes through the key row's Ctrl and Alt first: one key
  // takes them (an arrow as Ctrl+arrow), a paste passes as it is and they
  // wait for a key (term-keys.js, as the app's).
  function typed(d) {
    const { out, used } = withModifiers(d, { ctrl: ctrl !== 'off', alt: alt !== 'off' });
    if (used) {
      if (ctrl === 'once') ctrl = 'off';
      if (alt === 'once') alt = 'off';
    }
    send(out);
  }
  const latch = (v) => (v === 'off' ? 'once' : v === 'once' ? 'locked' : 'off');
  // Arrow and paging keys in the form the shell asked for (cursor keys can be "application" mode).
  const cursor = (c) => `${term?.modes.applicationCursorKeysMode ? '\x1bO' : '\x1b['}${c}`;
  // In the app's order (terminal_key_bar.dart): Esc and Tab, then Ctrl and
  // Alt (in the markup), then these.
  const firstKeys = [[t('keyCapEsc'), () => '\x1b'], [t('keyCapTab'), () => '\t']];
  const keys = [
    ['@arrow-fat-left', () => cursor('D'), t('keyLeft')], ['@arrow-fat-up', () => cursor('A'), t('keyUp')], ['@arrow-fat-down', () => cursor('B'), t('keyDown')], ['@arrow-fat-right', () => cursor('C'), t('keyRight')],
    ['|', () => '|'], ['/', () => '/'], ['~', () => '~'], ['-', () => '-'], ['$', () => '$'], ['*', () => '*'],
    [t('keyCapHome'), () => cursor('H')], [t('keyCapEnd'), () => cursor('F')], [t('keyCapPageUp'), () => '\x1b[5~'], [t('keyCapPageDown'), () => '\x1b[6~'],
  ];
  function press(make) {
    typed(make());
    term?.focus();
  }

  function setFont(delta) {
    setTerminalFont(fontSize + delta);
    fontSize = terminalPrefs.font;
    if (term) { term.options.fontSize = fontSize; fit?.fit(); sendSize(); }
  }
  function setTheme(key) {
    setTerminalTheme(key);
    themeKey = terminalPrefs.theme;
    if (term) term.options.theme = themeFor(key, pageAccent());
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
    const text = term?.getSelection();
    if (!text) return say(t('terminalSelectFirst'));
    try { await navigator.clipboard.writeText(text); say(t('terminalCopied')); } catch { say(t('terminalCopyBlocked'), true); }
  }
  async function paste() {
    try { term?.paste(await navigator.clipboard.readText()); } catch { say(t('terminalPasteBlocked'), true); }
    term?.focus();
  }
  // Find, as the app's: "3 of 12" (or No Matches) and Match Case.
  let matchCase = $state(false);
  let found = $state(null);
  const findCount = $derived(!query || !found ? '' : found.resultCount === 0 ? t('terminalFindNone')
    : t('terminalFindCount', { current: Math.max(1, found.resultIndex + 1), total: found.resultCount }));
  const find = (back = false) => {
    if (!query) {
      found = null;
      search?.clearDecorations();
      return;
    }
    const opts = { incremental: false, caseSensitive: matchCase, decorations: { matchBackground: '#ffe08a', activeMatchBackground: '#ffb347', matchOverviewRuler: '#ffe08a', activeMatchOverviewRuler: '#ffb347' } };
    back ? search?.findPrevious(query, opts) : search?.findNext(query, opts);
  };
  function closeFind() {
    found = null;
    finding = false;
    search?.clearDecorations();
    term?.focus();
  }
  function fullscreen() {
    if (document.fullscreenElement) document.exitFullscreen();
    else wrap?.requestFullscreen?.().then(() => setTimeout(() => { fit?.fit(); sendSize(); }, 200)).catch(() => say(t('terminalFullScreenFailed')));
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
        const done = { sleep: t('powerSleeping', { host: host?.label }), restart: t('powerRestarting', { host: host?.label }), shutdown: t('powerShuttingDown', { host: host?.label }) }[powerAsk.a];
        say(done);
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
        powerNote = r.message || t('powerFailed', { host: host?.label });
      }
    } catch (e) {
      powerNote = e.message;
    }
    powerBusy = false;
  }

  function startTerminal() {
    term = new Terminal({ cursorBlink: true, fontFamily: "'JetBrains Mono', ui-monospace, SFMono-Regular, Menlo, Consolas, monospace", fontSize, scrollback: 8000, allowProposedApi: true, theme: themeFor(themeKey, pageAccent()) });
    fit = new FitAddon();
    // The folder the shell says it's in (OSC 7), for Browse Files there.
    term.parser.registerOscHandler(7, (data) => {
      folder = folderFromOsc7(data) ?? folder;
      return true;
    });
    search = new SearchAddon();
    search.onDidChangeResults((r) => (found = r));
    term.loadAddon(fit);
    term.loadAddon(search);
    term.open(screen);
    hasTerm = true;
    fit.fit();
    // Two fingers pinch the text size, as the app's terminal (and the
    // choice sticks, as Settings' Font Size).
    let pinch = null;
    const apart = (e) => Math.hypot(e.touches[0].clientX - e.touches[1].clientX, e.touches[0].clientY - e.touches[1].clientY);
    screen.addEventListener('touchstart', (e) => { if (e.touches.length === 2 && apart(e) > 0) pinch = { from: apart(e), size: fontSize }; }, { passive: true });
    screen.addEventListener('touchmove', (e) => {
      if (!pinch || e.touches.length !== 2) return;
      e.preventDefault();
      const size = Math.round(pinch.size * (apart(e) / pinch.from));
      if (size !== fontSize) setTerminalFont(size);
    }, { passive: false });
    screen.addEventListener('touchend', (e) => { if (e.touches.length < 2) pinch = null; }, { passive: true });
    term.onData((d) => typed(d));
    // Left to the page or the browser (ownKey), not sent to the shell.
    term.attachCustomKeyEventHandler(ownKey);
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

{#if host && stage === 'form'}
  <p class="where muted">{endpoint}</p>
{:else if !host && stage === 'form'}
  <!-- The host, on its way or not found: never a blank page. -->
  <div class="host-load">{#if error}<LoadError {error} onRetry={loadHost} />{:else}<Spinner center />{/if}</div>
{/if}
{#if stage === 'form' && host}
  <SshSignIn bind:username bind:method bind:password bind:key bind:passphrase {ask} {endpoint} {error} idPrefix="t-{id}"
    note={t('terminalNothingKept')}
    onSubmit={() => { second.forget(); connect(null); }} onTrust={(fp) => connect(fp)} onDistrust={() => (ask = null)}>
    {#snippet extra()}
      {#if error && host?.mine && host.options?.mac}<button class="button" type="button" onclick={() => (waking = true)}><Icon name="lightning" size={16} />{t('hostsWakeAndConnect')}</button>{/if}
    {/snippet}
  </SshSignIn>
{:else if stage === 'prompts' && prompts}
  <!-- The host's own questions (keyboard-interactive), as the app's sign-in dialog. -->
  <SshPrompts {prompts} bind:answers title={host?.label ? t('sshSignInTo', { host: host.label }) : t('sshSignIn')} idPrefix="t-q-{id}" onAnswer={answer} onCancel={cancelPrompts} />
{:else if stage === 'connecting' && host}
  <SessionState inline kind="connecting" name={host.label} {endpoint} status={t('sessionStageConnecting')} onCancel={cancelPrompts} />
{:else if (stage === 'ended' || stage === 'failed') && host && !endedInView}
  <SessionState inline kind={stage} name={host.label} detail={error || (stage === 'ended' ? t('sessionEndedDetail') : '')} {technical}
    onRetry={stage === 'failed' ? () => connect(null) : again}
    onWake={canWake ? wakeNow : null}
    onBack={onBack ? () => { close(); onBack(); } : null} backLabel={t('sessionBackToComputers')}
    onEdit={() => { drop(); stage = 'form'; }} editLabel={t('sessionChangeSignIn')} />
{:else if error}
  <p class="error" role="alert">{error}</p>
{/if}
<!-- svelte-ignore a11y_no_static_element_interactions -->
<div class="wrap" class:hidden={stage !== 'terminal' && !endedInView} class:stale={reconnecting} style:--vh={viewHeight ? `${viewHeight}px` : null} bind:this={wrap} style="--term-bg: {THEMES[themeKey].theme.background}" onkeydown={findKey}>
  <div class="tools" role="toolbar" aria-label={t('settingsTerminal')}>
    <!-- The browser's own: text size and colors (the app's are a pinch and its
         settings), copy, paste and clear. -->
    <!-- Text and colors: in the row on a computer, behind Aa on a phone. -->
    {#snippet textTools()}
      <button type="button" class="tool" title={t('terminalSmallerText')} aria-label={t('terminalSmallerText')} onclick={() => setFont(-1)}>{t('terminalSmallerTextShort')}</button>
      <button type="button" class="tool" title={t('terminalLargerText')} aria-label={t('terminalLargerText')} onclick={() => setFont(1)}>{t('terminalLargerTextShort')}</button>
      <Select variant="inline" label={t('terminalColorScheme')} value={themeKey} onchange={setTheme} options={Object.entries(THEMES).map(([k, x]) => ({ value: k, label: x.name }))} />
    {/snippet}
    <span class="text-tools">{@render textTools()}</span>
    <span class="aa">
      <button type="button" class="tool" title={t('terminalTextAndColors')} aria-label={t('terminalTextAndColors')} aria-haspopup="dialog" aria-expanded={textOpen}
        onclick={() => (textOpen = !textOpen)}>Aa</button>
      {#if textOpen}<div class="pop" role="dialog" aria-label={t('terminalTextAndColors')}>{@render textTools()}</div>{/if}
    </span>
    <!-- On a touch screen, Copy and Paste are on the key row, by the keys. -->
    {#if !keyRow}
      <button type="button" class="tool" title={t('terminalCopySelection')} aria-label={t('terminalCopySelection')} onclick={copy}><Icon name="copy" size={18} /></button>
      <button type="button" class="tool" title={t('terminalPaste')} aria-label={t('terminalPaste')} onclick={paste}>{t('terminalPaste')}</button>
    {/if}
    <!-- Last, as in the app's tool bar. -->
    <button type="button" class="tool" title={t('terminalClearScreen')} aria-label={t('terminalClearScreen')} onclick={() => { textOpen = false; term?.clear(); term?.focus(); }}>{t('commonClear')}</button>
    {#if note}<span class="note" role="status">{note}</span>{/if}
    <!-- As the app's title bar: Full Screen, Find in Terminal, Browse Files,
         Power; on a phone the last three wait in More. -->
    <span class="end">
      {#if canFull}
        <button type="button" class="tool" title={isFull ? t('sessionExitFullScreen') : t('sessionFullScreen')} aria-label={isFull ? t('sessionExitFullScreen') : t('sessionFullScreen')} onclick={fullscreen}>
          <Icon name={isFull ? 'corners-in' : 'corners-out'} size={18} /></button>
      {/if}
      <span class="wide">
        <button type="button" class="tool" title={t('terminalFindShortcut')} aria-label={t('terminalFind')} aria-keyshortcuts="Control+Shift+F" onclick={() => { if (finding) closeFind(); else openFind(); }}><Icon name="magnifying-glass" size={18} /></button>
        <button type="button" class="tool" title={t('snippetsTitle')} aria-label={t('snippetsTitle')} aria-haspopup="dialog" onclick={() => (snippetsOpen = true)}><Icon name="notepad" size={18} /></button>
        {#if session}
          <button type="button" class="tool" class:on={filesOpen} aria-pressed={filesOpen} title={t('sshBrowseFiles')} aria-label={t('sshBrowseFiles')} onclick={() => { if (filesOpen) filesOpen = false; else openFiles(); }}><Icon name="folder-open" size={18} /></button>
          {#if actions.length}<button type="button" class="tool" title={t('powerMenu')} aria-label={t('powerMenu')} onclick={() => { powerOpen = true; }}><Icon name="plug-charging" size={18} /></button>{/if}
        {/if}
      </span>
      <span class="more">
        <button type="button" class="tool" title={t('commonMore')} aria-label={t('commonMore')} aria-haspopup="menu" aria-expanded={moreOpen} bind:this={moreBtn} onclick={() => { moreOpen = !moreOpen; }}><Icon name="dots-three-vertical" size={18} /></button>
        {#if moreOpen}
          <div class="menu" role="menu" tabindex="-1" aria-label={t('commonMore')} use:menuKeys={{ onClose: () => (moreOpen = false), trigger: moreBtn }}>
            <button type="button" class="item" role="menuitem" onclick={() => { moreOpen = false; openFind(); }}><Icon name="magnifying-glass" size={18} /><span>{t('terminalFind')}</span></button>
            <button type="button" class="item" role="menuitem" onclick={() => { moreOpen = false; snippetsOpen = true; }}><Icon name="notepad" size={18} /><span>{t('snippetsTitle')}</span></button>
            {#if session}
              <button type="button" class="item" role="menuitem" onclick={() => { moreOpen = false; if (filesOpen) filesOpen = false; else openFiles(); }}><Icon name="folder-open" size={18} /><span>{t('sshBrowseFiles')}</span></button>
              {#if actions.length}
                <hr>
                <button type="button" class="item" role="menuitem" onclick={() => { moreOpen = false; powerOpen = true; }}><Icon name="plug-charging" size={18} /><span>{t('powerMenu')}</span></button>
              {/if}
            {/if}
          </div>
        {/if}
      </span>
    </span>
  </div>
  {#if endedInView}
    <!-- Ended, the terminal still there to read, scroll and copy from (as a
         desktop terminal keeps a closed session's output): what happened,
         then the ended page's own ways on, Reconnect last, or Wake and Connect
         last when the host may be asleep (as the app's). -->
    <div class="ended-bar" role="alert">
      <span class="ended-what"><Icon name="link-break" size={18} /><span>{error || t('sessionEndedDetail')}</span></span>
      <span class="ended-acts">
        {#if technical}<button class="button text small" type="button" aria-expanded={endedDetails} onclick={() => (endedDetails = !endedDetails)}>{endedDetails ? t('sessionHideDetails') : t('sessionDetails')}</button>{/if}
        {#if onBack}<button class="button text small" type="button" onclick={() => { close(); onBack(); }}>{t('sessionBackToComputers')}</button>{/if}
        <button class="button text small" type="button" onclick={() => { drop(); stage = 'form'; }}>{t('sessionChangeSignIn')}</button>
        <button class="button small" class:primary={!canWake} type="button" onclick={again}>{t('sessionReconnect')}</button>
        {#if canWake}<button class="button primary small" type="button" onclick={wakeNow}><Icon name="lightning" size={16} />{t('hostsWakeAndConnect')}</button>{/if}
      </span>
      {#if technical && endedDetails}<pre class="ended-technical">{technical}</pre>{/if}
    </div>
  {/if}
  {#if reconnecting}<Reconnecting attempt={attempts} at={retryAt} onCancel={stopRetrying} onNow={retryNow} />{/if}
  {#if finding}
    <div class="find">
      <input type="search" placeholder={t('terminalFindHint')} bind:value={query} oninput={() => find()} aria-label={t('terminalFindHint')}
        onkeydown={(e) => { if (e.key === 'Enter') find(e.shiftKey); if (e.key === 'Escape') closeFind(); }}>
      {#if findCount}<span class="find-count" role="status">{findCount}</span>{/if}
      <button type="button" class="tool" class:on={matchCase} aria-pressed={matchCase} aria-label={t('terminalFindMatchCase')} title={t('terminalFindMatchCase')}
        onclick={() => { matchCase = !matchCase; search?.clearDecorations(); find(); }}><Icon name="text-aa" size={16} /></button>
      <button type="button" class="tool" aria-label={t('terminalFindOlder')} title={t('terminalFindOlder')} onclick={() => find(true)}><Icon name="caret-up" size={16} /></button>
      <button type="button" class="tool" aria-label={t('terminalFindNewer')} title={t('terminalFindNewer')} onclick={() => find()}><Icon name="caret-down" size={16} /></button>
      <button type="button" class="tool" aria-label={t('terminalFindClose')} onclick={closeFind}><Icon name="x" size={16} /></button>
    </div>
  {/if}
  <div class="screen" bind:this={screen}></div>
  {#if filesKept && session}
    <div class="files" hidden={!filesOpen}><FileBrowser id={0} name={host?.label ?? t('sshThisHost')} base={`/terminal/${session}/files`} at={filesAt} openNow /></div>
  {/if}
  {#if keyRow}
    <div class="keys" role="toolbar" aria-label={t('settingsShowKeyBar')}>
      <button type="button" class="key" aria-label={t('snippetsTitle')} title={t('snippetsTitle')} onclick={() => (snippetsOpen = true)}><Icon name="notepad" size={18} /></button>
      {#each firstKeys as [label, make] (label)}<button type="button" class="key" onclick={() => press(make)}>{label}</button>{/each}
      <button type="button" class="key" class:on={ctrl !== 'off'} class:locked={ctrl === 'locked'} aria-pressed={ctrl !== 'off'} onclick={() => { ctrl = latch(ctrl); }}>{t('keyCapCtrl')}</button>
      <button type="button" class="key" class:on={alt !== 'off'} class:locked={alt === 'locked'} aria-pressed={alt !== 'off'} onclick={() => { alt = latch(alt); }}>{t('keyCapAlt')}</button>
      {#each keys as [label, make, name] (label)}<button type="button" class="key" aria-label={name} onclick={() => press(make)}>{#if label.startsWith('@')}<Icon name={label.slice(1)} size={18} />{:else}{label}{/if}</button>{/each}
      <span class="sep" aria-hidden="true"></span>
      <button type="button" class="key" aria-label={t('terminalCopySelection')} onclick={copy}><Icon name="copy" size={18} /></button>
      <button type="button" class="key" onclick={paste}>{t('terminalPaste')}</button>
    </div>
  {/if}
</div>

{#if powerOpen}
  <!-- As PowerDialog and the app's Power panel, over this session's own
       connection: picked (restart and shut down confirmed), then the
       account's password if the machine asks for it. -->
  {@const label = host?.label ?? ''}
  {@const title = !powerAsk ? t('powerTitle', { host: label })
    : powerNeeds ? t('powerPasswordTitle')
    : powerAsk.a === 'restart' ? t('powerRestartTitle', { host: label })
    : powerAsk.a === 'shutdown' ? t('powerShutDownTitle', { host: label })
    : t('powerTitle', { host: label })}
  <Modal {title} onClose={() => { powerOpen = false; powerAsk = null; powerNote = ''; powerPassword = ''; powerBusy = false; powerNeeds = false; powerWrong = false; }}>
    {#snippet children(close)}
      {#if !powerAsk}
        <p class="muted power-via">{t('powerOverSsh')}</p>
        <PowerTiles actions={['sleep', 'restart', 'shutdown'].filter((a) => actions.includes(a))} mac={!!host?.options?.mac}
          onPick={(a) => { powerAsk = { a, verb: { sleep: t('powerSleep'), restart: t('powerRestart'), shutdown: t('powerShutDown') }[a] }; if (a === 'sleep') runPower(close); }} />
        <p class="muted power-closes"><Icon name="warning" size={16} />{t('powerClosesSessions')}</p>
      {:else if powerNeeds}
        <form class="power-sudo" onsubmit={(e) => { e.preventDefault(); if (powerPassword) runPower(close); }}>
          <p>{t('powerPasswordBody', { user: username, host: label })}</p>
          <div class="field">
            <label for="p-pass">{t('editorPassword')}</label>
            <PasswordInput id="p-pass" bind:value={powerPassword} autocomplete="current-password" />
          </div>
          {#if powerWrong}<p class="error" role="alert">{t('powerPasswordWrong')}</p>{/if}
          {#if powerNote}<p class="error" role="alert">{powerNote}</p>{/if}
          <div class="row end">
            <button class="button text" type="button" onclick={() => { powerAsk = null; powerNeeds = false; powerNote = ''; }} disabled={powerBusy}>{t('commonCancel')}</button>
            <button class="button {powerAsk.a === 'shutdown' ? 'danger' : 'primary'}" disabled={powerBusy || !powerPassword}>{powerBusy ? t('powerWorking', { host: label }) : powerAsk.verb}</button>
          </div>
        </form>
      {:else}
        {#if powerAsk.a !== 'sleep'}<p>{t('powerConfirmBody')}</p>{/if}
        {#if powerNote}<p class="error" role="alert">{powerNote}</p>{/if}
        <div class="row end">
          <button class="button text" type="button" onclick={() => { powerAsk = null; powerNote = ''; }} disabled={powerBusy}>{t('commonCancel')}</button>
          <button class="button {powerAsk.a === 'shutdown' ? 'danger' : 'primary'}" type="button" onclick={() => runPower(close)} disabled={powerBusy}>{powerBusy ? t('powerWorking', { host: label }) : powerAsk.verb}</button>
        </div>
      {/if}
    {/snippet}
  </Modal>
{/if}

{#if waking}
  <WakeFlow {host} mode="connect" ask={false} onDone={(r) => { waking = false; if (r === 'up' || r === 'anyway') { if (stage === 'ended') again(); else connect(null); } }} />
{/if}


{#if snippetsOpen}
  <!-- A snippet goes as typed text, Enter after it when it runs (the app's). -->
  <SnippetsDialog onSend={(text) => { send(text); term?.focus(); }} onClose={() => { snippetsOpen = false; term?.focus(); }} />
{/if}
<style>
  /* The host on its way, or why it isn't: centered in the page's width. */
  .host-load { max-width: 520px; padding-block: 40px; }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: var(--fs-meta); font-weight: 600; }
  .row { display: flex; gap: var(--s2); flex-wrap: wrap; }
  .row.end { justify-content: flex-end; }
  .where { margin: 0 0 var(--s3); font-size: var(--fs-body); }
  .files { min-width: 0; }
  .power-via { margin-top: -8px; font-size: var(--fs-meta); }
  .power-closes { display: flex; align-items: center; gap: var(--s2); font-size: var(--fs-meta); }
  .power-sudo { display: flex; flex-direction: column; gap: var(--s4); }
  .tool.on { background: var(--accent-muted); border-color: var(--accent); color: var(--accent); }
  .wrap { position: relative; display: flex; flex-direction: column; gap: var(--s2); border-radius: var(--r-md); }
  .wrap:fullscreen { padding: var(--s2); background: var(--term-bg); height: 100%; }
  .wrap.hidden { display: none; }
  .tools { display: flex; align-items: center; gap: 6px; flex-wrap: wrap; }
  .tool { height: 34px; min-width: 34px; padding: 0 10px; display: inline-flex; align-items: center; justify-content: center; gap: 6px; border-radius: var(--r-sm); border: 1px solid var(--border-strong);
    background: var(--raised); color: var(--text); font: inherit; font-size: var(--fs-meta); font-weight: 600; cursor: pointer; }
  .tool:hover { border-color: var(--border-hover); }
  /* The app's title bar buttons, at the end of the row as there. */
  .end { margin-left: auto; display: inline-flex; align-items: center; gap: 6px; }
  .wide { display: inline-flex; gap: 6px; }
  .more { position: relative; display: none; }
  @media (max-width: 599px) { .wide { display: none; } .more { display: inline-flex; } }
  .menu { position: absolute; top: 40px; right: 0; z-index: 5; min-width: 220px; padding: 6px 0; border-radius: var(--r-md); border: 1px solid var(--border-strong);
    background: var(--raised); box-shadow: var(--shadow-md); }
  .item { display: flex; align-items: center; gap: var(--s3); width: 100%; min-height: 44px; padding: 0 var(--s4); border: 0; background: transparent; color: var(--text);
    font: inherit; font-size: var(--fs-body); text-align: left; cursor: pointer; }
  .item:hover { background: var(--accent-muted); }
  .menu hr { margin: 6px 0; border: 0; border-top: 1px solid var(--border-strong); }
  .note { font-size: var(--fs-meta); color: var(--text-2); margin-left: 6px; }
  .find { display: flex; gap: 6px; }
  .find-count { align-self: center; flex: none; font-size: var(--fs-meta); color: var(--text-3); font-variant-numeric: tabular-nums; }
  .find input { flex: 1; min-width: 0; height: 34px; padding: 0 10px; border-radius: var(--r-sm); border: 1px solid var(--border-strong); background: var(--surface); color: var(--text); font: inherit; font-size: var(--fs-body); }
  /* A pinch sizes the text (above), never the page. */
  .screen { height: min(70vh, 640px); padding: 10px; border-radius: var(--r-md); background: var(--term-bg); overflow: hidden; touch-action: pan-x pan-y; }
  .wrap:fullscreen .screen { flex: 1; height: auto; min-height: 0; }
  /* On a phone, all the room above the keyboard: the page is the terminal's
     alone (no header, no bottom bar), less its bar, tools and key row. */
  @media (max-width: 760px) { .screen { height: calc(var(--vh, 100dvh) - 172px); min-height: 160px; } }
  .text-tools { display: contents; }
  .aa { position: relative; display: none; }
  .pop { position: absolute; top: 40px; left: 0; z-index: 5; display: flex; gap: 6px; flex-wrap: wrap; width: max-content; max-width: calc(100vw - 32px);
    padding: var(--s2); border-radius: var(--r-md); border: 1px solid var(--border-strong); background: var(--raised); box-shadow: var(--shadow-md); }
  @media (max-width: 599px) { .text-tools { display: none; } .aa { display: inline-flex; } }
  .keys .sep { flex: none; width: 1px; margin: var(--s1) 2px; background: var(--border-strong); }
  .keys { display: flex; gap: 6px; overflow-x: auto; padding-bottom: var(--s1); scrollbar-width: none; }
  .key { flex: none; min-width: 44px; height: 40px; padding: 0 var(--s3); border-radius: var(--r-sm); border: 1px solid var(--border-strong); background: var(--raised); color: var(--text); font: inherit; font-size: var(--fs-body); font-weight: 600; cursor: pointer; touch-action: manipulation; }
  .key.on { background: var(--accent-muted); border-color: var(--accent); color: var(--accent); }
  .key.locked { background: var(--accent-fill); color: var(--on-accent); }
  .ended-bar { display: flex; align-items: center; gap: var(--s2) var(--s3); flex-wrap: wrap; padding: var(--s2) var(--s2) var(--s2) var(--s3); border-radius: var(--r-md);
    border: 1px solid var(--border-strong); background: var(--raised); }
  .ended-what { display: inline-flex; align-items: center; gap: var(--s2); flex: 1 1 200px; min-width: 0; font-size: var(--fs-body); font-weight: 600; color: var(--text); }
  .ended-what :global(svg) { flex: none; color: var(--danger); }
  .ended-acts { display: inline-flex; align-items: center; gap: var(--s1); flex-wrap: wrap; margin-left: auto; }
  .ended-technical { flex: 1 1 100%; margin: 0; padding: var(--s2) var(--s3); border-radius: var(--r-sm); background: var(--surface); color: var(--text-2);
    font-family: var(--mono); font-size: 12px; white-space: pre-wrap; overflow-wrap: anywhere; user-select: text; }
  .button.small { height: 30px; padding: 0 var(--s3); font-size: var(--fs-meta); white-space: nowrap; }
  /* The terminal as it was while it reconnects: grayed under the note. */
  .wrap.stale .screen { filter: grayscale(1); opacity: 0.45; transition: opacity var(--move) var(--ease); }
  @media (prefers-reduced-motion: reduce) { .wrap.stale .screen { transition: none; } }
</style>
