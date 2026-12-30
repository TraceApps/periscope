<!-- A remote desktop (VNC or RDP) to a saved host, in a canvas: the server runs
     the connection and sends the pictures; the pointer and keys go back. Asks
     how to sign in each time (nothing is kept), and about a certificate the
     first time. -->
<script>
  import { terminalPrefs } from '../lib/terminal-prefs.svelte.js';
  import Select from '../lib/Select.svelte';
  import { api } from '../lib/api.js';
  import { t } from '../lib/i18n.js';
  import { ms, ease, exit, fadeIn, fadeOut, shutterFlash } from '../lib/motion.js';
  // A phone's More sheet goes back down as the app's bottom sheets: over
  // Tk.quick on the exit curve, its scrim fading with it. At once on a
  // wide window (a menu, as the app's) and with less motion.
  function sheetGone(node, { scrim }) {
    if (!node.classList.contains('sheet') && !scrim) return { duration: 0 };
    return { duration: ms('quick'), easing: exit, css: (x) => (scrim ? `opacity: ${x}` : `transform: translateY(${(1 - x) * 100}%)`) };
  }
  import { describeRdpError, mayBeAsleep } from '../lib/net-errors.js';
  import { bytes } from '../lib/health.js';
  import PasswordInput from '../lib/PasswordInput.svelte';
  import { scancode, keysym } from '../lib/keys.js';
  import Icon from '../lib/Icon.svelte';
  import Modal from '../lib/Modal.svelte';
  import DisplayOptions from '../lib/DisplayOptions.svelte';
  import WakeFlow from '../lib/WakeFlow.svelte';
  import SessionState from '../lib/SessionState.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import { claimArrival, arrival } from '../lib/lens.svelte.js';
  import Reconnecting from '../lib/Reconnecting.svelte';
  import HostKeyAsk from '../lib/HostKeyAsk.svelte';
  import { DesktopView, minimap } from '../lib/desktop-view.js';
  import { pointsAsMouse } from '../lib/pointer-edge.js';
  import { ARROW } from '../lib/cursor.g.js';
  import { TouchInterpreter } from '../lib/touch.js';
  import { capture as captureKeyboard } from '../lib/soft-keyboard.js';
  import { LAYOUTS, guessLayout, strokeFor, ALT_GR, SHIFT } from '../lib/keyboard-layouts.js';
  import { keyPacer } from '../lib/key-pacer.js';
  import { wheelNotches } from '../lib/wheel.js';
  import { heldKeys } from '../lib/held-keys.js';
  import { pasteKeys, pasteChord, applePlatform } from '../lib/paste-keys.js';
  import { clipboardStep } from '../lib/clipboard-step.js';
  import { desktopSize } from '../lib/desktop-size.js';
  import { afterEnd, afterSocketClose, endedOnPurpose, retryDelay, MAX_RETRIES } from '../lib/session-end.js';
  import PowerDialog from '../lib/PowerDialog.svelte';
  import { filesHostFor } from '../lib/power.js';
  import { sendPicture, smallPicture } from '../lib/picture.js';
  import { toast } from '../lib/toast.svelte.js';
  import { sessionDark } from '../lib/appearance.svelte.js';
  import { menuKeys } from '../lib/menu-keys.js';
  import TransferRow from '../lib/TransferRow.svelte';
  import { fileIcon, rowMeta } from '../lib/file-rows.js';
  import { ago } from '../lib/time.js';
  import { toolbarChord, cadChord, barStep } from '../lib/bar-keys.js';
  import { throughServer, rttText, rttLevel } from '../lib/round-trip.js';
  import * as sessionPrefs from '../lib/session-prefs.js';
  import DisconnectConfirm from '../lib/DisconnectConfirm.svelte';
  import { watchTransfers, transfersGoing, mayLeave, folderNames, uploadConflicts } from '../lib/uploads.js';
  import { onDestroy, tick } from 'svelte';

  let { id, onBack } = $props();
  // Settings > Remote Desktop's session choices, as the app's: read as the
  // page opens (they're changed on the Settings page).
  const askBeforeLeaving = sessionPrefs.confirmDisconnect();
  const speed = sessionPrefs.pointerSpeed();
  const scrollSign = sessionPrefs.naturalScroll() ? 1 : -1;
  const magnifierOn = sessionPrefs.magnifier();
  let confirming = $state(false);
  // Disconnect, from the menu: asked first when Settings says so, and
  // always while files are on their way (that question then is the one),
  // before anything is closed: staying keeps the session and the files.
  async function disconnect() {
    if (transfersGoing()) {
      if (!mayLeave(t('filesLeaveBody'))) return;
    } else if (askBeforeLeaving) { confirming = true; return; }
    close();
    // Browse Files goes first (stopping what it was sending), so leaving
    // the page doesn't ask again.
    await tick();
    onBack();
  }
  // Closing or reloading the tab on a live session: the browser's own
  // question, when Settings says to ask.
  $effect(() => {
    if (!askBeforeLeaving) return;
    const guard = (e) => { if (stage === 'screen' && !leaving) { e.preventDefault(); e.returnValue = ''; } };
    addEventListener('beforeunload', guard);
    return () => removeEventListener('beforeunload', guard);
  });
  let host = $state(null);
  // Waking the host after it didn't answer, as the app's Wake and Connect.
  let waking = $state(false);
  // The last try ended with the host saying nothing at all (timed out, no
  // route to it), as a sleeping one does: Wake and Connect is offered on the
  // page that says so, first try or a drop, as the app's (mayBeAsleep).
  let asleep = $state(false);
  let stage = $state('form');
  // Dark around the picture (connecting, the desktop, why it ended),
  // whatever the page's theme, as the app's session and the viewer are; the
  // sign-in form before it is the console's own page.
  $effect(() => sessionDark(stage !== 'form'));
  onDestroy(() => sessionDark(false));
  let username = $state('');
  let password = $state('');
  let domain = $state('');
  let useDrive = $state(true);
  let auth = $state('auto');
  let options = $state({});
  let gatewayPassword = $state('');
  // What signed in, in this tab's memory only, to sign in again if the connection drops.
  let creds = $state.raw(null);
  let leaving = false;
  let attempts = $state(0);
  let reconnecting = $state(false);
  let retryTimer = null;
  let stableTimer = null;
  // Pictures drawn on the connection now open.
  let drawnThisTime = 0;
  // Pictures received and dealt with on it, as the server is told.
  let takenThisTime = 0;
  // Recording and picture-in-picture, from the canvas.
  let recorder = null, recDest = null, recTick = null, recStart = 0, pipVideo = null;
  let recording = $state(false);
  let recElapsed = $state('0:00');
  let error = $state('');
  // The protocol's own words, behind Details, when the error puts them another way.
  let technical = $state('');
  // Connected, and signing in: the connecting line says so.
  let signingIn = $state(false);
  // Signed in, and the first picture not here yet: "Waiting for the first
  // picture", as the app's and the viewer's; the toolbar comes with it.
  let pictured = $state(false);
  let ask = $state(null);
  let size = $state({ width: 0, height: 0 });
  let clipboardText = $state('');
  let canvas = $state(null);
  let holder = $state(null);

  // A small picture of the desktop for its card, as a computer's (the app's
  // sessions send theirs too): soon after it shows, every minute while it's
  // in view, and as this closes.
  function keepPicture(closing) {
    if (!canvas || !canvas.width || (!closing && document.hidden)) return;
    sendPicture(`/api/hosts/${id}/picture`, smallPicture(canvas, canvas.width, canvas.height));
  }
  $effect(() => {
    const first = setTimeout(() => keepPicture(false), 8000);
    const every = setInterval(() => keepPicture(false), 60000);
    // The tab closing: its picture is kept, and what was being recorded is
    // saved (the viewer does the same).
    const closing = () => { keepPicture(true); stopRecording(); };
    addEventListener('pagehide', closing);
    return () => {
      clearTimeout(first);
      clearInterval(every);
      removeEventListener('pagehide', closing);
      keepPicture(true);
    };
  });
  // Sound (RDP): played as it arrives, a little behind so it doesn't stutter.
  let audio = null;
  let playAt = 0;
  let muted = $state(false);
  // The microphone (RDP): the computer asks for it and says the rate; this page
  // then sends what the browser hears, in 20 ms pieces, until it's closed or muted.
  let micOn = $state(false);
  let micMuted = $state(false);
  let micError = $state('');
  // The session's shared folder (RDP): a drive on the remote, files here.
  let drive = $state(null);
  let files = $state([]);
  let filesOpen = $state(false);
  let sending = $state(null);
  let driveTimer = null;
  let driveError = $state('');
  let socket = null;
  let ctx = null;
  let buttons = 0;
  let queue = Promise.resolve();
  let resizeTimer = null;
  let observer = null;
  // The viewer's own controls, as the app's session screen has them.
  let viewerEl = $state(null);
  let barOpen = $state(true);
  let menuOpen = $state(false);
  let moreBtn = $state(null);
  let isFull = $state(false);
  let viewOnly = $state(false);
  let notice = $state('');
  let info = $state(false);
  let mods = $state({ ctrl: false, alt: false, shift: false, meta: false });
  const coarse = typeof matchMedia === 'function' && matchMedia('(pointer: coarse)').matches;
  // Special Keys: shown from the start on a touch screen, as the app's key
  // bar, unless Special Keys is off in Settings.
  let keysOpen = $state(coarse && terminalPrefs.specialKeys);
  // What the browser can do: full screen (not on an iPhone) and
  // picture-in-picture (not in Firefox), the latter on the bar where there's
  // room and in More on a phone, as the app's.
  const canFull = typeof document !== 'undefined' && !!document.fullscreenEnabled;
  const canPip = typeof document !== 'undefined' && !!document.pictureInPictureEnabled;
  let wide = $state(typeof innerWidth === 'number' ? innerWidth >= 520 : true);
  $effect(() => {
    const r = () => { wide = innerWidth >= 520; };
    addEventListener('resize', r);
    return () => removeEventListener('resize', r);
  });
  // A touch screen at all (a tablet with a trackpad, a laptop with a touch
  // screen): the phone's keyboard is offered.
  const touchy = coarse || (typeof matchMedia === 'function' && matchMedia('(any-pointer: coarse)').matches);
  // A touch screen's Touch Mode: this browser's choice (Settings > Remote
  // Desktop, and the session's own button), shared with the agent's viewer,
  // as the app keeps one Touch Mode for every kind of session.
  const TOUCH_KEY = 'periscope-viewer-touch';
  let touchMode = $state(coarse ? (() => { try { return localStorage.getItem(TOUCH_KEY) === 'direct' ? 'direct' : 'trackpad'; } catch { return 'trackpad'; } })() : 'direct');
  // Where the desktop sits in the viewer (zoomed, panned), as the app's.
  const view = new DesktopView();
  let shown = $state({ x: 0, y: 0, width: 0, height: 0, fitted: true, scale: 1 });
  let userZoomed = false;
  let scalingApplied = false;
  let areaPortrait = null;
  let areaObserver = null;
  // The phone's keyboard: a hidden field that takes its typing.
  let kbEl = $state(null);
  let kbFocused = $state(false);
  // How much of the window the keyboard covers, and how far it has shrunk
  // the visible part since it opened (which says it's up).
  let kbOverlay = $state(0);
  let kbTop = $state(0);
  let kbShrink = $state(0);
  let baseHeight = 0;
  const kbUp = $derived(kbFocused && kbShrink > 80);
  // Typed keys go one at a time over RDP, as the app sends them.
  const pacer = keyPacer();
  // The remote's pointer picture, for the trackpad cursor.
  let cursorShape = $state(null);
  // The magnifier over a finger, pointing directly at a desktop drawn small.
  let loupe = $state(null);
  let loupeCanvas = $state(null);
  let stats = $state({ fps: 0, kbps: 0 });
  let frames = 0, received = 0, statTimer = null, barTimer = null, noticeTimer = null;
  // The round trip's halves: this page to the server (a ping every 2 s) and
  // the server to the computer (its connection's, said once a second).
  let pageRtt = null, computerRtt = null, pingTimer = null;
  // Performance, as the app's overlay: the last half minute, newest last.
  // On or off is this browser's, the same choice as the agent viewer's.
  let statsHistory = $state([]);
  let statsOn = $state(false);
  try { statsOn = localStorage.getItem('periscope-viewer-stats') === '1'; } catch {}
  function showStats(on) {
    statsOn = on;
    try { localStorage.setItem('periscope-viewer-stats', on ? '1' : '0'); } catch {}
  }
  const kbpsText = (k) => (k >= 1000 ? `${(k / 1000).toFixed(k >= 10000 ? 0 : 1)} Mb/s` : `${k} kb/s`);
  // The frames-a-second trace, as the app's: a line with a soft fill.
  const spark = $derived.by(() => {
    const v = statsHistory.map((s) => s.fps);
    if (v.length < 2) return null;
    const top = Math.max(30, ...v), W = 64, H = 22, step = W / 29, start = W - step * (v.length - 1);
    const pts = v.map((f, i) => `${(start + step * i).toFixed(1)},${(H - Math.min(1, f / top) * H).toFixed(1)}`);
    return { line: `M${pts.join('L')}`, fill: `M${pts.join('L')}L${W},${H}L${start.toFixed(1)},${H}Z` };
  });
  // The mouse captured (pointer lock): it moves the computer's pointer by how
  // far it goes, and can't leave the session; Esc lets it go.
  const canCapture = typeof document !== 'undefined' && 'requestPointerLock' in Element.prototype
    && typeof matchMedia === 'function' && matchMedia('(any-pointer: fine)').matches;
  let mouseCaptured = $state(false);
  // A mouse (or a touchpad) pointed last, not a finger: no trackpad cursor.
  let mouseNow = $state(false);
  // Power and Browse Files go through SSH to the same machine.
  let powerOpen = $state(false);
  let sendInput = $state(null);

  async function loadHost() {
    error = null;
    try {
      const r = await api('GET', `/hosts/${id}`);
      host = r;
      if (host) {
        username = host.username;
        auth = host.auth || 'auto';
        options = { ...(host.options ?? {}) };
        useDrive = options.drive !== false;
        document.title = `${host.label}, ${t('settingsRemoteDesktop')}`;
      } else {
        error = t('sessionHostGone');
      }
    } catch (e) {
      error = e.message;
    }
  }

  $effect(() => {
    loadHost();
    return () => close();
  });

  // Each start has a number; a stop (or a newer start) while one is waiting on the
  // browser's permission or the worklet cancels it, so a microphone is never
  // turned on after it was told to stop.
  let micGen = 0;
  let micStream = null;
  let micCtx = null;
  let micNode = null;

  async function micStart(rate) {
    micStop(false);
    const gen = micGen;
    micError = '';
    let ctx = null;
    try {
      micStream ??= await navigator.mediaDevices.getUserMedia({ audio: { channelCount: 1, echoCancellation: true, noiseSuppression: true } });
      if (gen !== micGen) { if (!micCtx) micRelease(); return; }
      ctx = new AudioContext({ sampleRate: rate });
      await ctx.audioWorklet.addModule('/mic-worklet.js');
      if (gen !== micGen) { ctx.close().catch(() => {}); return; }
      const node = new AudioWorkletNode(ctx, 'mic', { numberOfInputs: 1, numberOfOutputs: 0 });
      ctx.createMediaStreamSource(micStream).connect(node);
      const piece = Math.round(rate / 50);
      let held = new Float32Array(0);
      node.port.onmessage = (e) => {
        if (gen !== micGen) return;
        const f = e.data;
        const next = new Float32Array(held.length + f.length);
        next.set(held);
        next.set(f, held.length);
        held = next;
        while (held.length >= piece) {
          if (!micMuted && socket?.readyState === 1) {
            const out = new Uint8Array(1 + piece * 2);
            out[0] = 5;
            const dv = new DataView(out.buffer);
            for (let i = 0; i < piece; i++) {
              const v = Math.max(-1, Math.min(1, held[i]));
              dv.setInt16(1 + i * 2, v < 0 ? v * 0x8000 : v * 0x7fff, true);
            }
            socket.send(out);
          }
          held = held.slice(piece);
        }
      };
      micCtx = ctx;
      micNode = node;
      micOn = true;
    } catch (e) {
      try { ctx?.close(); } catch {}
      if (gen !== micGen) return;
      console.warn('microphone:', e?.name, e?.message);
      micOn = false;
      micError = e?.name === 'NotAllowedError' ? t('sessionMicBlocked') : t('sessionMicUnavailable');
      // Said, not only in the button's tooltip: a phone has no hover, and a
      // crossed-out microphone alone says nothing of why.
      say(micError);
    }
  }

  // Lets go of the microphone itself (the browser's recording light).
  function micRelease() {
    micStream?.getTracks().forEach((t) => t.stop());
    micStream = null;
  }

  // Stops sending, and cancels a start still waiting; [release] also lets go of
  // the microphone itself.
  function micStop(release = true) {
    micGen++;
    try { micNode?.disconnect(); } catch {}
    try { micCtx?.close(); } catch {}
    micNode = null;
    micCtx = null;
    if (release) micRelease();
    micOn = false;
  }

  function close() {
    micStop(true);
    leaving = true;
    clearTimeout(retryTimer);
    clearTimeout(stableTimer);
    reconnecting = false;
    awaitingVisible = false;
    stopRecording();
    try { pipVideo?.srcObject && document.pictureInPictureElement === pipVideo && document.exitPictureInPicture(); } catch {}
    clearInterval(statTimer);
    clearInterval(pingTimer);
    clearTimeout(mapTimer);
    clearTimeout(barTimer);
    releaseMouse();
    // Anything still held is let go while the computer can still be told.
    letGo();
    if (document.fullscreenElement) document.exitFullscreen?.().catch(() => {});
    try { socket?.close(); } catch {}
    socket = null;
    clearInterval(driveTimer);
    try { audio?.close(); } catch {}
    audio = null;
    drive = null;
    filesOpen = false;
    observer?.disconnect();
    observer = null;
    pacer.cancel();
    sendQueue = [];
    // The file on its way stops too (its partial copy is the server's to
    // remove), so nothing counts as still going once the session's closed.
    sendingStop?.();
    sending = null;
    interp.dispose();
    loupe = null;
    try { kbEl?.blur(); } catch {}
  }

  const send = (m) => socket?.readyState === 1 && socket.send(JSON.stringify(m));
  function toggleTouch() {
    touchMode = touchMode === 'trackpad' ? 'direct' : 'trackpad';
    try { localStorage.setItem(TOUCH_KEY, touchMode); } catch {}
    say(touchMode === 'trackpad' ? t('sessionTouchTrackpadHint') : t('sessionTouchDirectHint'));
  }
  // A phone's bar: the name and four (one button for the moment, View Only
  // or the microphone, then Special Keys and More, which takes the rest),
  // as the app's and the browser viewer's.
  const micShown = $derived(host?.protocol === 'rdp' && !!creds?.options?.microphone);
  // The desktop's last picture and its system, for the connecting and
  // ended screens, as the app shows them.
  const lastPicture = $derived(host?.picture ? `/api/hosts/${id}/picture?t=${host.picture}` : null);
  const hostOs = $derived(host?.options?.os?.id ? { id: host.options.os.id, kernel: host.options.os.kernel, name: host.options.os.name ?? '' } : null);
  const endpoint = $derived(host ? `${host.protocol.toUpperCase()}, ${host.username ? `${host.username}@` : ''}${host.address}${host.port !== (host.protocol === 'rdp' ? 3389 : 5900) ? `:${host.port}` : ''}` : '');

  // Again, with what was typed (kept in this tab only, as for a dropped
  // connection), or the form when nothing was.
  function again() {
    close();
    error = '';
    technical = '';
    if (!refill()) { stage = 'form'; return; }
    connect(null);
  }
  // What signed in last, back in the form (its password was cleared once in).
  function refill() {
    if (!creds) return false;
    ({ username, password, domain, auth, gatewayPassword, useDrive } = creds);
    options = { ...creds.options };
    return true;
  }

  function connect(trust, retry = false, counted = true) {
    signingIn = false;
    error = '';
    technical = '';
    asleep = false;
    ask = null;
    leaving = false;
    if (!retry) {
      attempts = 0;
      creds = { username, password, domain, auth, options: { ...options }, gatewayPassword, useDrive };
      viewOnly = options.view_only === true;
      pictured = false;
      muted = options.sound === false;
      micMuted = false;
      stage = 'connecting';
      userZoomed = false;
      scalingApplied = false;
      view.setMinZoom(1);
      view.setZoom(1);
      applyView();
    }
    const c = creds ?? { username, password, domain, auth, options, gatewayPassword, useDrive };
    // Made in the click that asked to connect, which is what lets it play.
    if (host?.protocol === 'rdp' && !audio) {
      try { audio = new (window.AudioContext || window.webkitAudioContext)(); playAt = 0; } catch { audio = null; }
    }
    const proto = location.protocol === 'https:' ? 'wss' : 'ws';
    socket = new WebSocket(`${proto}://${location.host}/api/hosts/${id}/screen`);
    // This connection, and whether the server has said it's over (its
    // socket closing after that isn't a second drop).
    const mine = socket;
    let over = false;
    // Whether this connection signed in, and has shown a picture since.
    let signedIn = false;
    drawnThisTime = 0;
    takenThisTime = 0;
    socket.binaryType = 'arraybuffer';
    queue = Promise.resolve();
    socket.onopen = () => {
      signingIn = true;
      // The window in the screen's own pixels, and its scale (see
      // desktop-size.js), so a dense screen gets a sharp desktop.
      const box = viewerEl?.getBoundingClientRect();
      askedDpr = window.devicePixelRatio || 1;
      const want = desktopSize(box?.width || 1280, box?.height || 720, askedDpr);
      socket.send(JSON.stringify({
        username: c.username, password: c.password, domain: c.domain, auth: c.auth, options: c.options, gateway_password: c.gatewayPassword,
        trust: trust ?? null, drive: host?.protocol === 'rdp' && c.useDrive, microphone: host?.protocol === 'rdp' && c.options?.microphone === true,
        width: want.w, height: want.h, scale: want.s,
        // The server is told how many pictures have been drawn (below), so
        // it sends no more than this page and its link keep up with.
        acks: true,
      }));
    };
    socket.onmessage = (e) => {
      if (typeof e.data === 'string') {
        const m = JSON.parse(e.data);
        if (m.type === 'ready') {
          signedIn = true;
          if (reconnecting) {
            reconnecting = false;
            error = '';
            technical = '';
            say(t('sessionReconnected'));
            // Back for half a minute before the count starts over, as the
            // app's: a computer that lets it in and drops it each time is
            // given up on after three.
            clearTimeout(stableTimer);
            stableTimer = setTimeout(() => { attempts = 0; }, 30000);
          }
          if (stage !== 'screen') {
            stage = 'screen';
            password = '';
            frames = 0; received = 0;
            statsHistory = [];
            if (!hostList) loadHostList();
            pageRtt = computerRtt = null;
            clearInterval(pingTimer);
            const ping = () => send({ t: 'ping', at: performance.now() });
            ping();
            pingTimer = setInterval(ping, 2000);
            statTimer = setInterval(() => {
              stats = { fps: frames, kbps: Math.round((received * 8) / 1000), rtt: throughServer(pageRtt, computerRtt) };
              statsHistory = [...statsHistory.slice(-29), stats];
              frames = 0; received = 0;
            }, 1000);
            queueMicrotask(() => { if (!touchy) canvas?.focus(); watchSize(); });
          }
          resizeTo(m.width, m.height);
          if (!scalingApplied) { scalingApplied = true; defaultScaling(); }
        } else if (m.type === 'pong') pageRtt = performance.now() - m.at;
        else if (m.type === 'link') computerRtt = m.rtt;
        else if (m.type === 'size') resizeTo(m.width, m.height);
        else if (m.type === 'clipboard') fromComputer(m.text);
        else if (m.type === 'drive') { drive = m.token; loadFiles(); }
        else if (m.type === 'mic') { if (m.rate > 0) micStart(m.rate); else micStop(false); }
        else if (m.type === 'hostkey') { over = true; finish('form'); ask = m; }
        else if (m.type === 'error' || m.type === 'closed') {
          // The session is over on the server's side: its socket goes (and
          // its place among the server's open desktops with it).
          over = true;
          try { mine.close(); } catch {}
          const hadPicture = stage === 'screen' && pictured;
          // The link from the server to the computer dropped (or a retry
          // found it still down): signed in again, as the app does. Not an
          // end made on purpose at the computer.
          // A retry that signed in and was closed before a picture: the
          // sign-in was turned down (a password changed since), which is
          // final, as is one the server says was refused.
          const refusedOnRetry = retry && signedIn && drawnThisTime === 0;
          if (afterEnd(m, { hadPicture, haveSignIn: !!creds, attempts, refusedOnRetry }) === 'retry') {
            error = m.error ?? '';
            technical = m.technical ?? '';
            asleep = mayBeAsleep(m.technical ?? m.error);
            reconnect();
            return;
          }
          const onPurpose = endedOnPurpose(m.technical ?? m.error ?? null);
          // Why the computer ended it, in words, when it said (someone else
          // connected, it was idle too long), as the app says it.
          const said = describeRdpError(m.code, host?.label ?? '');
          error = said ?? (onPurpose && hadPicture ? t('sessionEndedRemotely', { host: host?.label ?? '' })
            : refusedOnRetry && !m.final ? t('sessionSignInRefused', { detail: m.error ?? t('sessionClosedByServer') })
            : m.error ?? (hadPicture && attempts >= MAX_RETRIES ? t('sessionConnectionLost') : ''));
          technical = m.technical ?? (onPurpose && hadPicture ? m.error ?? '' : '');
          // Not when the computer said why (a code, an end made there, a
          // sign-in turned down): only a network failure, as the app's.
          asleep = !said && !onPurpose && !refusedOnRetry && mayBeAsleep(m.technical ?? m.error);
          finish(m.type === 'closed' || hadPicture ? 'ended' : 'failed');
        }
      } else {
        const data = e.data;
        received += data.byteLength;
        const picture = [1, 2].includes(new Uint8Array(data, 0, 1)[0]);
        // Each picture, once it's been dealt with (drawn, or not: one that
        // couldn't be still counts, or the server would wait on it for
        // good), is said to the server, which holds the next ones back
        // while this page or the link to it is behind.
        queue = queue.then(() => draw(data, mine)).catch(() => {}).then(() => {
          if (picture && mine === socket) send({ t: 'a', n: ++takenThisTime });
        });
      }
    };
    socket.onclose = () => {
      if (mine !== socket || leaving || over) return;
      // Gone before the first picture: it never got in.
      if (stage === 'screen' && pictured) {
        // Back from another app to a session the server closed for
        // silence (a phone): signed in again at once, when the page shows,
        // and not counted as one of the three tries. Once: if that fails,
        // it's a drop like any other.
        const how = retry && !counted ? 'retry' : afterSocketClose({ hidden: document.hidden, sinceVisible: performance.now() - visibleAt });
        if (how === 'retry') reconnect();
        else comeBack(how === 'when-visible');
      } else if (stage === 'connecting' || stage === 'screen') { error ||= t('sessionClosedByServer'); finish('failed'); }
    };
  }

  // The session is over (ended, failed, or back at the form for a
  // certificate): nothing of it is left running. What was being recorded is
  // saved, a captured mouse is yours again (or the page's buttons couldn't
  // be clicked), and full screen is left, since it shows only the desktop.
  function finish(to) {
    micStop(true);
    clearTimeout(retryTimer);
    clearTimeout(stableTimer);
    retryAt = 0;
    reconnecting = false;
    awaitingVisible = false;
    stopRecording();
    releaseMouse();
    letGo();
    pacer.cancel();
    if (document.fullscreenElement) document.exitFullscreen?.().catch(() => {});
    stage = to;
  }

  // The connection dropped while it was in use: sign in again, a few times,
  // with what was typed, which is only in this tab's memory.
  function reconnect() {
    // Out of tries: ended, with what was typed kept (in this tab only), so
    // Reconnect signs in again however the session ended.
    if (!creds || attempts >= MAX_RETRIES) { error ||= t('sessionConnectionLost'); finish('ended'); return; }
    attempts++;
    reconnecting = true;
    clearTimeout(stableTimer);
    // What was recorded is saved now, whether or not it connects again, and
    // a captured mouse is let go: the note's buttons need a pointer.
    stopRecording();
    releaseMouse();
    // Nothing is held on a computer that isn't there; typed keys still
    // waiting are dropped.
    letGo();
    pacer.cancel();
    // The old session's microphone stops with it; the new one asks for it again.
    micStop(false);
    clearInterval(driveTimer);
    drive = null; filesOpen = false;
    // 2, 4, then 8 s, as the app waits, counted down in the note.
    retryAt = Date.now() + retryDelay(attempts);
    retryTimer = setTimeout(retryNow, retryAt - Date.now());
  }
  // Signs in again without a wait or a count (see afterSocketClose):
  // [wait] until the page is showing.
  let awaitingVisible = false;
  function comeBack(wait) {
    reconnecting = true;
    retryAt = 0;
    micStop(false);
    clearInterval(driveTimer);
    drive = null; filesOpen = false;
    stopRecording();
    releaseMouse();
    letGo();
    pacer.cancel();
    if (wait) { awaitingVisible = true; return; }
    connect(null, true, false);
  }
  // When the page last came to the front.
  let visibleAt = -Infinity;
  $effect(() => {
    const shown = () => {
      if (document.hidden) return;
      visibleAt = performance.now();
      if (awaitingVisible) { awaitingVisible = false; if (reconnecting && !leaving) connect(null, true, false); }
    };
    document.addEventListener('visibilitychange', shown);
    addEventListener('pageshow', shown);
    return () => { document.removeEventListener('visibilitychange', shown); removeEventListener('pageshow', shown); };
  });
  // When the next try starts (0 once it has).
  let retryAt = $state(0);
  function retryNow() {
    clearTimeout(retryTimer);
    retryAt = 0;
    connect(null, true);
  }
  // Cancel: given up on, with the picture as it was.
  function stopRetrying() {
    clearTimeout(retryTimer);
    retryAt = 0;
    reconnecting = false;
    close();
    stage = 'ended';
    error ||= t('sessionConnectionLost');
  }

  function resizeTo(width, height) {
    size = { width, height };
    if (canvas) { canvas.width = width; canvas.height = height; ctx = canvas.getContext('2d'); }
    view.resize({ remote: { width, height } });
    if (!virtual.x && !virtual.y) virtual = { x: width / 2, y: height / 2 };
    virtual = { x: Math.min(virtual.x, width - 1), y: Math.min(virtual.y, height - 1) };
    // A new desktop size decides the default again, until the person has
    // zoomed for themselves.
    if (scalingApplied && !userZoomed) defaultScaling();
    else applyView();
  }

  // The desktop follows the window, after it stops changing. Measured from
  // the window, not the room the picture gets, so the key row or the phone's
  // keyboard coming and going doesn't resize the computer, as in the app.
  function watchSize() {
    if (!viewerEl || observer) return;
    observer = new ResizeObserver(() => {
      clearTimeout(resizeTimer);
      resizeTimer = setTimeout(requestSize, 500);
    });
    observer.observe(viewerEl);
  }
  // The window moved to a screen of another density (or the browser was
  // zoomed) with its size in CSS pixels unchanged: asked again in the new
  // screen's pixels. A resolution query matches one value, so it's made
  // again after each change; the window's own resize and its coming to the
  // front are looked at too, for a browser that doesn't say.
  let askedDpr = 0;
  $effect(() => {
    if (typeof matchMedia !== 'function') return;
    let query = null;
    const look = () => {
      const now = window.devicePixelRatio || 1;
      if (!askedDpr || now === askedDpr) return;
      arm();
      clearTimeout(resizeTimer);
      resizeTimer = setTimeout(requestSize, 500);
    };
    const arm = () => {
      query?.removeEventListener('change', look);
      query = matchMedia(`(resolution: ${window.devicePixelRatio || 1}dppx)`);
      query.addEventListener('change', look);
    };
    arm();
    addEventListener('resize', look);
    addEventListener('focus', look);
    return () => { query?.removeEventListener('change', look); removeEventListener('resize', look); removeEventListener('focus', look); };
  });
  function requestSize() {
    if (kbFocused || !viewerEl || stage !== 'screen') return;
    const b = viewerEl.getBoundingClientRect();
    if (!b.width || !b.height) return;
    askedDpr = window.devicePixelRatio || 1;
    send({ t: 'r', ...desktopSize(b.width, b.height, askedDpr) });
  }

  // Shows the view as the model has it.
  function applyView() {
    const r = view.rect;
    const moved = r.x !== shown.x || r.y !== shown.y || r.width !== shown.width;
    shown = { ...r, fitted: view.isFitted, scale: view.scale };
    if (loupe) drawLoupe();
    if (moved && view.overflows) pokeMap();
  }

  // The app's minimap while zoomed: the whole desktop small, live, with the
  // part on screen outlined; it shows while the view moves, then fades, and
  // dragging on it moves the view there.
  let mapShown = $state(false), mapCanvas = $state(null), mapTimer = null, mapPaint = null;
  const map = $derived.by(() => {
    void shown;
    return stage === 'screen' && size.width ? minimap(view, innerWidth >= 600 ? 200 : 140, 110) : null;
  });
  function pokeMap(hold = 1400) {
    mapShown = true;
    clearTimeout(mapTimer);
    mapTimer = setTimeout(() => { mapShown = false; }, hold);
  }
  function paintMap() {
    const c = mapCanvas;
    if (!c || !canvas || !canvas.width) return;
    const dpr = window.devicePixelRatio || 1;
    const w = Math.round(c.clientWidth * dpr), h = Math.round(c.clientHeight * dpr);
    if (c.width !== w || c.height !== h) { c.width = w; c.height = h; }
    const g = c.getContext('2d');
    g.imageSmoothingQuality = 'medium';
    g.drawImage(canvas, 0, 0, w, h);
  }
  // Live while it shows, ten times a second.
  $effect(() => {
    if (!mapShown || !map || !mapCanvas) return;
    paintMap();
    mapPaint = setInterval(paintMap, 100);
    return () => clearInterval(mapPaint);
  });
  function mapMove(e) {
    const m = map;
    if (!m) return;
    const b = e.currentTarget.getBoundingClientRect();
    userZoomed = true;
    view.centerOn((e.clientX - b.left) / m.k, (e.clientY - b.top) / m.k);
    applyView();
  }
  function mapDown(e) {
    e.stopPropagation();
    e.currentTarget.setPointerCapture?.(e.pointerId);
    mapMove(e);
  }
  function mapDrag(e) {
    pokeMap();
    if (e.buttons || e.pointerType === 'touch') mapMove(e);
  }

  // The app's Automatic scaling: fit, unless that wastes most of the screen
  // (a wide desktop on an upright phone), then fill it.
  function defaultScaling() {
    view.setZoom(view.fitWastesArea ? view.coverZoom : 1);
    applyView();
  }

  // The room the picture has; turning the phone decides the default again,
  // until the person has zoomed for themselves.
  $effect(() => {
    if (!holder) return;
    areaObserver = new ResizeObserver(() => {
      const b = holder.getBoundingClientRect();
      if (!b.width || !b.height) return;
      view.resize({ area: { width: b.width, height: b.height } });
      const portrait = b.height > b.width;
      if (areaPortrait != null && portrait !== areaPortrait && scalingApplied && !userZoomed) view.setZoom(view.fitWastesArea ? view.coverZoom : 1);
      areaPortrait = portrait;
      applyView();
    });
    areaObserver.observe(holder);
    return () => { areaObserver?.disconnect(); areaObserver = null; };
  });

  // Fit to Window and Actual Size (one remote pixel to one screen pixel).
  function toggleZoom() {
    userZoomed = true;
    if (view.isFitted) {
      const actual = view.actualSizeZoom(window.devicePixelRatio || 1);
      view.setMinZoom(actual);
      view.setZoom(actual);
    } else view.setZoom(1);
    applyView();
  }

  async function inflate(bytes) {
    const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('deflate-raw'));
    return new Uint8Array(await new Response(stream).arrayBuffer());
  }

  // 16-bit PCM from the remote, scheduled one block after another.
  function play(buffer) {
    if (!audio || muted) return;
    const v = new DataView(buffer);
    const channels = Math.max(1, v.getUint8(1));
    const rate = v.getUint32(2, true);
    const samples = Math.floor((buffer.byteLength - 6) / 2 / channels);
    if (!samples || !rate) return;
    const block = audio.createBuffer(channels, samples, rate);
    for (let c = 0; c < channels; c++) {
      const out = block.getChannelData(c);
      for (let i = 0; i < samples; i++) out[i] = v.getInt16(6 + (i * channels + c) * 2, true) / 32768;
    }
    const src = audio.createBufferSource();
    src.buffer = block;
    src.connect(audio.destination);
    if (recDest) src.connect(recDest);
    const now = audio.currentTime;
    // Behind (a pause, a slow link): start again with a short cushion.
    if (playAt < now + 0.02) playAt = now + 0.12;
    // Far ahead (a stall, a throttled tab, then a burst): drop the late sound
    // rather than play it seconds after the picture.
    if (playAt > now + 0.6) return;
    src.start(playAt);
    playAt += block.duration;
  }

  async function loadFiles() {
    if (!drive) return;
    try {
      files = (await api('GET', `/screen-drive/${drive}`)).files;
      driveError = '';
    } catch (e) {
      driveError = e.message;
    }
  }
  let filesTouched = 0;
  function toggleFiles() {
    filesOpen = !filesOpen;
    filesTouched = Date.now();
    clearInterval(driveTimer);
    if (filesOpen) { loadFiles(); driveTimer = setInterval(loadFiles, 3000); }
  }
  // [then(ok)]: called once it's over, for the next one.
  function sendFile(list, then = () => {}) {
    const file = list?.[0];
    if (!file || !drive) return;
    sending = { name: sendNames.get(file) ?? file.name, done: 0, total: file.size };
    // Said as a notice, as the app does: the list's own line goes with the
    // next look at the list, a moment later.
    const notAdded = (error) => say(t('sharedAddFailed', { name: sendNames.get(file) ?? file.name, error }));
    const xhr = new XMLHttpRequest();
    // Cancel: this file stops (the server drops what it half wrote), and
    // the next waiting goes on.
    sendingStop = () => xhr.abort();
    xhr.open('PUT', `/api/screen-drive/${drive}/file?name=${encodeURIComponent(sendNames.get(file) ?? file.name)}`);
    xhr.upload.onprogress = (e) => { sending = { ...sending, done: e.loaded }; };
    xhr.onload = () => {
      sending = null;
      const ok = xhr.status === 200;
      if (!ok) {
        let why = t('sessionUploadFailed');
        try { why = JSON.parse(xhr.responseText).error || why; } catch {}
        notAdded(why);
      }
      loadFiles();
      then(ok);
    };
    xhr.onerror = () => { sending = null; notAdded(t('sessionUploadBrokeOff')); then(false); };
    xhr.onabort = () => { sending = null; say(t('filesCanceled')); then(false); };
    xhr.send(file);
  }
  let sendingStop = null;
  // Delete asks first, as every other Delete of a file (the app's Shared
  // Files too), and says why when it can't.
  let deleting = $state(null);
  async function removeFile(name, close) {
    close();
    try { await api('DELETE', `/screen-drive/${drive}/file?name=${encodeURIComponent(name)}`); } catch (e) { say(t('filesDeleteFailed', { error: e.message })); }
    loadFiles();
  }

  async function draw(buffer, from) {
    const v = new DataView(buffer);
    const kind = v.getUint8(0);
    if (kind === 4) { play(buffer); return; }
    if (kind === 3) {
      const [w, h, hx, hy] = [1, 3, 5, 7].map((o) => v.getUint16(o, true));
      if (!w || !h) { if (canvas) canvas.style.cursor = 'default'; cursorShape = null; return; }
      const px = await inflate(new Uint8Array(buffer, 9));
      const tmp = document.createElement('canvas');
      tmp.width = w; tmp.height = h;
      tmp.getContext('2d').putImageData(new ImageData(new Uint8ClampedArray(px), w, h), 0, 0);
      const url = tmp.toDataURL();
      if (canvas) canvas.style.cursor = `url(${url}) ${hx} ${hy}, default`;
      cursorShape = { url, w, h, hx, hy };
      return;
    }
    const [x, y, w, h] = [1, 3, 5, 7].map((o) => v.getUint16(o, true));
    if (!ctx) return;
    if (kind === 1 || kind === 2) {
      frames++;
      // Pictures of a connection since replaced aren't this one's.
      if (from === socket) drawnThisTime++;
      if (!pictured) {
        pictured = true;
        barOpen = true;
        // The toolbar folds into its tab a few seconds after the picture comes.
        barLater();
      }
    }
    if (kind === 1) {
      const px = await inflate(new Uint8Array(buffer, 9));
      ctx.putImageData(new ImageData(new Uint8ClampedArray(px), w, h), x, y);
    } else if (kind === 2) {
      const bitmap = await createImageBitmap(new Blob([new Uint8Array(buffer, 9)], { type: 'image/jpeg' }));
      ctx.drawImage(bitmap, x, y);
      bitmap.close();
    }
    if (loupe) drawLoupe();
  }

  // Where a pointer is in the viewer, and on the desktop in its own pixels.
  function local(e) {
    const r = holder.getBoundingClientRect();
    return { x: e.clientX - r.left, y: e.clientY - r.top };
  }
  function at(e) {
    const p = local(e);
    const q = view.toRemote(p.x, p.y);
    return { x: Math.round(q.x), y: Math.round(q.y) };
  }

  // The mouse (and a pen, and a touchpad hovering) as before: where it is,
  // with its buttons, whatever Touch Mode is set. Zoomed in, the desktop
  // stays still under it and scrolls only while it pushes against an edge
  // (pointer-edge.js), as the app's and the viewer's.
  function mouse(e) {
    if (mouseCaptured) {
      // Captured: by how far it moved, one to one with what is on screen.
      if (viewOnly) return;
      const s = view.scale || 1;
      virtual = { x: clamp(virtual.x + (e.movementX || 0) / s, 0, Math.max(0, size.width - 1)), y: clamp(virtual.y + (e.movementY || 0) / s, 0, Math.max(0, size.height - 1)) };
      if (!view.isFitted) { view.ensureVisible(virtual.x, virtual.y); applyView(); }
      buttons = e.buttons;
      // The movement itself, unscaled, as games want it (RDP sends it as
      // it is where the server takes it), with the place as reckoned here
      // (for VNC, and RDP servers that only take places); whole pixels,
      // the rest carried to the next.
      moved.x += e.movementX || 0;
      moved.y += e.movementY || 0;
      const dx = Math.trunc(moved.x), dy = Math.trunc(moved.y);
      moved.x -= dx;
      moved.y -= dy;
      send({ t: 'm', dx, dy, x: Math.round(virtual.x), y: Math.round(virtual.y), b: buttons });
      return;
    }
    // The trackpad cursor goes while a mouse points, and comes back where
    // it left the computer's pointer when a finger moves it again. A pen
    // points where it is too, but isn't the mouse: the cursor stays, and
    // it pushes no edge.
    if (pointsAsMouse(e, false)) {
      mouseNow = true;
      edgeArmed = true;
      edgeFollow(e);
    }
    if (viewOnly) return;
    buttons = e.buttons;
    // Where a captured mouse starts from.
    const p = at(e);
    virtual = p;
    send({ t: 'p', ...p, b: e.buttons });
  }
  // Where a mouse is while it may push against an edge of a zoomed
  // desktop; a frame at a time, the desktop slides under it, and the
  // computer's pointer goes where it now is.
  let edgeAt = null, edgeFrame = 0, edgeLast = 0;
  function edgeFollow(e) {
    if (!view.overflows) { edgeAt = null; return; }
    edgeAt = local(e);
    if (edgeFrame) return;
    edgeLast = performance.now();
    edgeFrame = requestAnimationFrame(edgeStep);
  }
  function edgeStep() {
    edgeFrame = 0;
    if (!edgeAt || mouseCaptured) return;
    const now = performance.now();
    const dt = (now - edgeLast) / 1000;
    edgeLast = now;
    const moved = view.edgeScroll(edgeAt.x, edgeAt.y, dt);
    // Away from the edges, or at the desktop's own: nothing until the mouse
    // moves again. (A frame straight after the move, the clock not yet on,
    // tries again.)
    if (!moved && dt > 0) return;
    if (moved) {
      applyView();
      if (!viewOnly) {
        const q = view.toRemote(edgeAt.x, edgeAt.y);
        virtual = { x: Math.round(q.x), y: Math.round(q.y) };
        send({ t: 'p', ...virtual, b: buttons });
      }
    }
    edgeFrame = requestAnimationFrame(edgeStep);
  }
  onDestroy(() => cancelAnimationFrame(edgeFrame));
  // Pushing against the top edge reaches the toolbar (and opens it): the
  // edge keeps going over it and its tab, as the app's and the viewer's.
  // So does the Special Keys bar below the desktop, past its bottom edge,
  // until a press there (the key still goes) or the mouse leaves the
  // window. Anywhere else (a panel, a menu) it stops. After a press
  // anywhere, or once out of the window, the key bar waits for the mouse
  // back over the desktop, as the app's.
  const barUnder = (el) => !!el?.closest?.('.viewer .bar, .viewer .tab, .viewer .keybar');
  let edgeArmed = false;
  function barEdgeMove(e) { if (pointsAsMouse(e, false) && !mouseCaptured) edgeFollow(e); }
  function barEdgeLeave(e) { if (!holder?.contains(e.relatedTarget) && !barUnder(e.relatedTarget)) edgeAt = null; }
  function keysEdgeMove(e) { if (edgeArmed) barEdgeMove(e); }
  $effect(() => {
    const press = (e) => { edgeArmed = false; if (!holder?.contains(e.target) && !e.target?.closest?.('.viewer .bar, .viewer .tab')) edgeAt = null; };
    const out = (e) => { if (!e.relatedTarget) { edgeArmed = false; edgeAt = null; } };
    addEventListener('pointerdown', press, true);
    document.addEventListener('pointerout', out);
    return () => { removeEventListener('pointerdown', press, true); document.removeEventListener('pointerout', out); };
  });
  // The toolbar, as the viewer's and the app's: its tab opens it (a click,
  // or the mouse reaching it at the top edge), and it folds away 3 s after
  // the pointer leaves it, or at a press on the picture. Not while its menu
  // is open, or while the pointer is on it.
  let overBar = false;
  // More: under its button, its right edge on the button's, as the app's
  // and the viewer's; on a phone, a sheet up from above the special keys.
  let menuAt = $state(null);
  let kbBarHeight = $state(0);
  function toggleMenu() {
    if (!menuOpen && moreBtn && viewerEl) {
      const b = moreBtn.getBoundingClientRect();
      const v = viewerEl.getBoundingClientRect();
      menuAt = { top: Math.round(b.bottom - v.top + 8), right: Math.max(8, Math.round(v.right - b.right - 5)) };
    }
    menuOpen = !menuOpen;
  }
  // The bar slides down and fades in, and back up as it goes, as the
  // app's: 1.6 times its own height, over the move token on its ease; at
  // once with less motion.
  // A notice comes down 8 into place as it fades in and goes back up as it
  // fades out (move, on ease then exit); a new one crosses the old. As the
  // app's and the viewer's.
  const noticeIn = () => ({ duration: ms('move'), easing: ease,
    css: (x) => `opacity: ${x}; transform: translate(-50%, ${(1 - x) * -8}px)` });
  const noticeOut = () => ({ duration: ms('move'), easing: exit,
    css: (x) => `opacity: ${x}; transform: translate(-50%, ${(1 - x) * -8}px)` });
  function barSlide(node) {
    return { duration: ms('move'), easing: ease,
      css: (x) => `opacity: ${x}; transform: translate(-50%, ${(1 - x) * -160}%)` };
  }
  function openBar() {
    clearTimeout(barTimer);
    barOpen = true;
  }
  function closeBar() {
    clearTimeout(barTimer);
    menuOpen = false;
    barOpen = false;
    overBar = false;
  }
  function barLater() {
    clearTimeout(barTimer);
    // Not while the keyboard is on it.
    barTimer = setTimeout(() => { if (!menuOpen && !overBar && !barEl?.contains(document.activeElement)) barOpen = false; }, 3000);
  }
  // Ctrl+Alt+Home (bar-keys.js): the toolbar, with focus on its first
  // button, as the viewer's and the app's. The keys held for it are let go
  // on the computer as the picture loses focus.
  let barEl = $state(null);
  async function barFromKeys() {
    openBar();
    await tick();
    barEl?.querySelector('button')?.focus();
  }
  // The menu closed with the pointer elsewhere: the bar's 3 s start then.
  $effect(() => {
    if (!menuOpen && barOpen && pictured && !overBar) barLater();
  });
  // After a button on the bar or in More, typing goes to the computer
  // again (the phone's keyboard if it's up), not to the button, which
  // Space or Enter would press a second time. Not when it opened something
  // of the page's own to type or choose in.
  function backToDesktop() {
    // Nor from the Shared Files panel, just opened or being used.
    setTimeout(() => {
      const inFiles = filesOpen && (Date.now() - filesTouched < 300 || !!document.activeElement?.closest?.('.files'));
      if (stage === 'screen' && !menuOpen && !info && !powerOpen && !confirming && !inFiles) refocus();
    }, 0);
  }
  function afterPress(node) {
    node.addEventListener('click', backToDesktop);
    return { destroy: () => node.removeEventListener('click', backToDesktop) };
  }
  function barEvents(node) {
    const enter = () => { overBar = true; clearTimeout(barTimer); };
    const leave = () => { overBar = false; barLater(); };
    // Left and Right (Home and End) along it, as a toolbar's; Escape puts
    // it away, typing going back to the computer.
    const keys = (e) => {
      if (e.key === 'Escape') { e.preventDefault(); closeBar(); refocus(); return; }
      const all = [...node.querySelectorAll('button')];
      const next = barStep(e.key, all.indexOf(document.activeElement), all.length);
      if (next === null) return;
      e.preventDefault();
      all[next].focus();
    };
    // The keyboard left the bar (Tab on, or focus back on the picture):
    // it folds away 3 s later, as after the pointer leaves. Not for More's
    // menu, which holds it open itself.
    const out = (e) => {
      const to = e.relatedTarget;
      if (to && (node.contains(to) || to.closest?.('.menu'))) return;
      if (!overBar) barLater();
    };
    node.addEventListener('pointerenter', enter);
    node.addEventListener('pointerleave', leave);
    node.addEventListener('pointermove', barEdgeMove);
    node.addEventListener('pointerleave', barEdgeLeave);
    node.addEventListener('keydown', keys);
    node.addEventListener('focusout', out);
    return { destroy: () => { node.removeEventListener('pointerenter', enter); node.removeEventListener('pointerleave', leave); node.removeEventListener('pointermove', barEdgeMove); node.removeEventListener('pointerleave', barEdgeLeave); node.removeEventListener('keydown', keys); node.removeEventListener('focusout', out); overBar = false; } };
  }
  function pointerDown(e) {
    if (barOpen && pictured) closeBar();
    menuOpen = false;
    if (e.pointerType === 'touch') {
      mouseNow = false;
      // Taps belong to the desktop: the phone's keyboard stays up.
      e.preventDefault();
      if (!kbFocused) canvas?.focus({ preventScroll: true });
      try { holder.setPointerCapture(e.pointerId); } catch {}
      touch(e);
      return;
    }
    if (e.target !== canvas) return;
    canvas.focus();
    if (!mouseCaptured) canvas.setPointerCapture(e.pointerId);
    mouse(e);
  }
  function pointerMove(e) {
    // A finger goes as touch; a touchpad that says it's touch while it
    // hovers (a tablet's keyboard cover) points, as a mouse.
    if (e.pointerType === 'touch' && !pointsAsMouse(e, interp.touches.has(e.pointerId))) return touch(e);
    if (e.target !== canvas) return;
    mouse(e);
  }
  function pointerUp(e) {
    if (e.pointerType === 'touch') return touch(e);
    if (e.target !== canvas) return;
    mouse(e);
  }

  // Touch, as the app reads it (see touch.js): a tap clicks, a long press
  // right-clicks, two fingers scroll (or pan a zoomed desktop when pointing
  // directly), a pinch zooms, three fingers bring up the keyboard. Trackpad
  // mode moves a cursor; direct mode points where the finger is.
  let virtual = $state({ x: 0, y: 0 });
  // A captured mouse's movement short of a whole pixel, carried over.
  const moved = { x: 0, y: 0 };
  let wheelAcc = { x: 0, y: 0 };
  // Button numbers (0 left, 1 middle, 2 right) as the browser's button bits.
  const BIT = [1, 4, 2];
  const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));
  const sendPointer = () => { if (!viewOnly) send({ t: 'p', x: Math.round(virtual.x), y: Math.round(virtual.y), b: buttons }); };
  const actions = {
    pointerAt(x, y) {
      virtual = view.toRemote(x, y);
      sendPointer();
    },
    pointerBy(dx, dy) {
      // One to one with what is on screen, plus acceleration for fast strokes
      // so crossing a large desktop doesn't take several swipes.
      const accel = (1 + clamp(Math.hypot(dx, dy) / 18, 0, 2)) * speed;
      const s = view.scale || 1;
      virtual = { x: clamp(virtual.x + (dx / s) * accel, 0, Math.max(0, size.width - 1)), y: clamp(virtual.y + (dy / s) * accel, 0, Math.max(0, size.height - 1)) };
      if (!view.isFitted) { view.ensureVisible(virtual.x, virtual.y); applyView(); }
      sendPointer();
    },
    press(b) { buttons |= BIT[b]; sendPointer(); },
    release(b) { buttons &= ~BIT[b]; sendPointer(); },
    click(b, where) {
      if (where) virtual = view.toRemote(where.x, where.y);
      actions.press(b);
      actions.release(b);
    },
    twoFingerDrag(dx, dy) {
      // Pointing directly at a zoomed desktop, two fingers pan the view, as
      // anything zoomed on a phone. Otherwise they scroll the computer, the
      // content following the fingers.
      if (touchMode === 'direct' && !view.isFitted) {
        userZoomed = true;
        view.panBy(dx, dy);
        applyView();
        return;
      }
      if (viewOnly) return;
      // Natural: the content follows the fingers. Off: as a wheel.
      wheelAcc = { x: wheelAcc.x - scrollSign * dx / 40, y: wheelAcc.y - scrollSign * dy / 40 };
      const notch = (k) => {
        const n = Math.trunc(wheelAcc[k]);
        if (!n) return 0;
        wheelAcc[k] -= n;
        return n;
      };
      const ny = notch('y'), nx = notch('x');
      const where = { x: Math.round(virtual.x), y: Math.round(virtual.y) };
      for (let i = 0; i < Math.abs(ny); i++) send({ t: 'w', ...where, dx: 0, dy: Math.sign(ny) });
      for (let i = 0; i < Math.abs(nx); i++) send({ t: 'w', ...where, dx: Math.sign(nx), dy: 0 });
    },
    pinch(scale, fx, fy, dfx, dfy) {
      userZoomed = true;
      hideLoupe();
      view.zoomAt(scale, fx, fy);
      view.panBy(dfx, dfy);
      applyView();
    },
    longPressArmed() {
      try { navigator.vibrate?.(15); } catch {}
      loupeArmed = true;
      showLoupe(loupeLast);
    },
    threeFingerTap() { toggleKeyboard(); },
  };
  const interp = new TouchInterpreter(actions);
  $effect(() => { interp.mode = touchMode; });
  function touch(e) {
    const p = local(e);
    if (e.type === 'pointerdown') {
      if (!interp.busy) wheelAcc = { x: 0, y: 0 };
      loupeDown(e.pointerId, p);
      interp.down(e.pointerId, p.x, p.y);
    } else if (e.type === 'pointermove') {
      if (!interp.touches.has(e.pointerId)) return;
      loupeMove(e.pointerId, p);
      interp.move(e.pointerId, p.x, p.y);
    } else {
      loupeUp(e.pointerId);
      if (e.type === 'pointercancel') interp.cancel(e.pointerId);
      else interp.up(e.pointerId);
    }
  }
  // Where the trackpad cursor is drawn.
  const cursorAt = $derived.by(() => {
    void shown;
    return view.toScreen(virtual.x, virtual.y);
  });

  // The magnifier: pointing directly at a desktop drawn small, the finger
  // hides what it aims at, so once it's held there a close-up shows above it
  // (and follows as it slides on). Not on a plain drag, and not once zoomed in
  // far enough that what's under the finger is big enough to hit.
  const LOUPE = 124;
  let loupeFinger = null, loupeLast = { x: 0, y: 0 }, loupeArmed = false, loupeFrame = 0;
  const loupeWanted = () => magnifierOn && touchMode === 'direct' && stage === 'screen' && view.scale < 0.5;
  function showLoupe(p) {
    if (loupeFinger == null || !loupeWanted()) return;
    loupe = p;
    drawLoupe();
  }
  function hideLoupe() {
    loupeFinger = null;
    loupe = null;
  }
  function loupeDown(id, p) {
    // A second finger: a pinch or a scroll, not aiming.
    if (loupeFinger != null) { hideLoupe(); return; }
    loupeFinger = id;
    loupeLast = p;
    loupeArmed = false;
  }
  function loupeMove(id, p) {
    if (id !== loupeFinger) return;
    loupeLast = p;
    if (loupeArmed) showLoupe(p);
  }
  function loupeUp(id) {
    if (id === loupeFinger) hideLoupe();
  }
  // The loupe's place: above the finger, unless that runs off the top.
  const loupeBox = $derived.by(() => {
    if (!loupe) return null;
    const lift = 56;
    let cy = loupe.y - LOUPE / 2 - lift;
    if (cy - LOUPE / 2 < 8) cy = loupe.y + LOUPE / 2 + lift;
    const w = holder?.clientWidth ?? 0;
    const cx = clamp(loupe.x, LOUPE / 2 + 6, Math.max(LOUPE / 2 + 6, w - LOUPE / 2 - 6));
    return { left: cx - LOUPE / 2, top: cy - LOUPE / 2 };
  });
  function drawLoupe() {
    if (loupeFrame) return;
    loupeFrame = requestAnimationFrame(() => {
      loupeFrame = 0;
      const c = loupeCanvas, p = loupe;
      if (!c || !p || !canvas) return;
      const dpr = window.devicePixelRatio || 1;
      const px = Math.round(LOUPE * dpr);
      if (c.width !== px) { c.width = px; c.height = px; }
      const g = c.getContext('2d');
      // About 1.6 screen pixels a desktop pixel, between 2 and 6 times.
      const m = clamp(1.6 / Math.max(view.scale, 0.01), 2, 6);
      const z = view.scale * m;
      const rx = (p.x - view.origin.x) / view.scale, ry = (p.y - view.origin.y) / view.scale;
      const span = LOUPE / z;
      g.fillStyle = '#000';
      g.fillRect(0, 0, px, px);
      g.imageSmoothingEnabled = m < 4;
      // The part of the desktop under the finger, clipped to the desktop.
      const sx = Math.max(0, rx - span / 2), sy = Math.max(0, ry - span / 2);
      const ex = Math.min(size.width, rx + span / 2), ey = Math.min(size.height, ry + span / 2);
      if (ex > sx && ey > sy) {
        const k = px / span;
        g.drawImage(canvas, sx, sy, ex - sx, ey - sy, (sx - (rx - span / 2)) * k, (sy - (ry - span / 2)) * k, (ex - sx) * k, (ey - sy) * k);
      }
      // The crosshair, in the accent.
      const mid = px / 2, gap = 4 * dpr, len = 9 * dpr;
      g.strokeStyle = getComputedStyle(document.documentElement).getPropertyValue('--accent').trim() || '#e2b451';
      g.lineWidth = 1.5 * dpr;
      g.lineCap = 'round';
      g.beginPath();
      g.moveTo(mid - gap - len, mid); g.lineTo(mid - gap, mid);
      g.moveTo(mid + gap, mid); g.lineTo(mid + gap + len, mid);
      g.moveTo(mid, mid - gap - len); g.lineTo(mid, mid - gap);
      g.moveTo(mid, mid + gap); g.lineTo(mid, mid + gap + len);
      g.stroke();
    });
  }

  function wheel(e) {
    e.preventDefault();
    if (viewOnly) return;
    // In notches: a touchpad's many small movements add up to one at a time
    // (see wheel.js), as the viewer's and the app's.
    const n = notches(e.deltaX, e.deltaY, e.deltaMode);
    if (!n.x && !n.y) return;
    const where = mouseCaptured ? { x: Math.round(virtual.x), y: Math.round(virtual.y) } : at(e);
    for (let i = 0; i < Math.max(Math.abs(n.x), Math.abs(n.y)); i++) {
      send({ t: 'w', ...where, dx: i < Math.abs(n.x) ? Math.sign(n.x) : 0, dy: i < Math.abs(n.y) ? Math.sign(n.y) : 0 });
    }
  }
  const notches = wheelNotches();

  // Capture Mouse, as the app's: the browser's pointer lock on the desktop.
  // The pointer is drawn where the computer has it, starting where the
  // mouse was.
  function captureMouse() {
    if (!canvas || viewOnly) return;
    try {
      const ask = canvas.requestPointerLock({ unadjustedMovement: true });
      // Raw movement isn't everywhere; the plain kind is.
      if (ask?.catch) ask.catch(() => { try { canvas.requestPointerLock()?.catch?.(() => say(t('sessionMouseNotCaptured'))); } catch {} });
      // A browser that answers with an event, not a promise (Firefox,
      // Safari); said only if this ask is what it refused.
      else document.addEventListener('pointerlockerror', () => { if (!mouseCaptured) say(t('sessionMouseNotCaptured')); }, { once: true });
    } catch { say(t('sessionMouseNotCaptured')); }
  }
  function releaseMouse() {
    if (document.pointerLockElement && document.pointerLockElement === canvas) document.exitPointerLock?.();
  }
  $effect(() => {
    const changed = () => {
      const now = !!canvas && document.pointerLockElement === canvas;
      if (now === mouseCaptured) return;
      mouseCaptured = now;
      if (now) say(t('sessionMouseCapturedEsc'));
      // Let go with a button held: the button too.
      else if (buttons) { buttons = 0; sendPointer(); }
    };
    document.addEventListener('pointerlockchange', changed);
    return () => document.removeEventListener('pointerlockchange', changed);
  });
  let cadEnd = false;
  function key(e, down) {
    if (down && toolbarChord(e) && pictured) { e.preventDefault(); barFromKeys(); return; }
    // Ctrl+Alt+End: Ctrl+Alt+Del on the computer, which Windows keeps from
    // every page, as in the app and Microsoft's Remote Desktop. Its End
    // isn't the computer's when it's let go either.
    // Held down, it's said once: its repeats stay here, as the viewer's.
    if (down && cadChord(e) && pictured) { e.preventDefault(); cadEnd = true; if (!viewOnly && !e.repeat) ctrlAltDel(); return; }
    if (down && e.repeat && cadEnd && (e.code === 'End' || e.key === 'End')) { e.preventDefault(); return; }
    if (!down && cadEnd && (e.code === 'End' || e.key === 'End')) { e.preventDefault(); cadEnd = false; return; }
    // The page's own shortcuts stay with the page only when it isn't focused.
    if (viewOnly) { e.preventDefault(); return; }
    const k = { id: e.code || e.key, sym: keysym(e), code: scancode(e) };
    // The paste chord (Ctrl+V; Cmd+V on a Mac) pastes what's copied here
    // (see paste-keys.js): V's keydown is the browser's, for its paste; the
    // keys after it wait their turn. Not with Share Clipboard off, when
    // it's a key like any other.
    const isV = e.code === 'KeyV';
    const chord = clipShared && isV && pasteChord(e, apple);
    // On a Mac, to a computer that isn't one, Cmd+V is pressed there as
    // Ctrl+V (Cmd held there would be Win+V).
    if (chord && apple && !remoteApple) k.asCtrl = true;
    const pasting = paster.key(k, down, { isV, chord });
    if (pasting === 'browser') return;
    e.preventDefault();
    if (pasting === 'held') return;
    // A release whose key went down in the page (Escape on the toolbar or
    // a menu) isn't the computer's, as in the viewer.
    if (!down && !held.has(k.id)) return;
    // A modifier whose release went to another window is let go first.
    held.reconcile(e);
    sendTracked(k, down);
  }
  const apple = applePlatform();
  const remoteApple = $derived(host?.options?.os?.id === 'macos');
  // A key sent, and kept track of while it's down.
  function sendTracked(k, down) {
    if (k.asCtrl) {
      // Cmd is let go there first; Ctrl goes down around V.
      if (down) {
        held.letGoOf('MetaLeft');
        held.letGoOf('MetaRight');
        sendTracked(CTRL, true);
      }
      sendTracked({ id: k.id, sym: k.sym, code: k.code }, down);
      if (!down) sendTracked(CTRL, false);
      return;
    }
    if (down) held.press(k.id, k.sym, k.code);
    else held.released(k.id);
    send({ t: 'k', sym: k.sym, code: k.code, down });
  }
  const CTRL = { id: 'ControlLeft', sym: 0xffe3, code: 0x1d };
  const paster = pasteKeys({
    send: sendTracked,
    toClipboard: (text) => toComputer(text),
    missed: () => say(t('sessionPasteNotShared', { host: host?.label ?? '' })),
  });

  // The clipboard, in step with the computer's, as the agent viewer's and
  // the app's Share Clipboard (this browser's choice in Settings > Remote
  // Desktop, on unless turned off): what's copied there comes here at once
  // where the browser lets the page write (a secure page, in front), and is
  // owed until a click where it doesn't (see clipboard-step.js); what's
  // copied here goes there when the paste chord pastes it, or whenever the
  // page comes to the front once the browser has let it read. More has both
  // by hand, for a browser that allows neither and with Share Clipboard off.
  const clipShared = sessionPrefs.shareClipboard();
  const clip = clipboardStep({ write: (text) => navigator.clipboard.writeText(text), focused: () => document.hasFocus() });
  let clipReadable = null;
  function fromComputer(text) {
    clipboardText = text;
    if (clipShared) clip.fromComputer(text);
  }
  // The most text the server passes on (screen.rs): more is said, not cut
  // short without a word.
  const CLIPBOARD_MOST = 100000;
  function toComputer(text) {
    if (!text || viewOnly) return false;
    if (text.length > CLIPBOARD_MOST && [...text].length > CLIPBOARD_MOST) {
      say(t('sessionClipboardTooLarge', { host: host?.label ?? '' }), 6000);
      return false;
    }
    clip.sent(text);
    send({ t: 'c', text });
    return true;
  }
  $effect(() => {
    if (!clipShared) return;
    let status = null;
    navigator.permissions?.query({ name: 'clipboard-read' }).then((s) => {
      status = s;
      clipReadable = s.state;
      s.onchange = () => { clipReadable = s.state; };
    }).catch(() => {});
    const front = async () => {
      if (stage !== 'screen' || clipReadable !== 'granted') return;
      try {
        const text = await navigator.clipboard.readText();
        if (text && text !== clip.last) toComputer(text);
      } catch {}
    };
    const away = () => clip.blurred();
    // Owed since the page couldn't write: a click is when it can.
    const click = () => { clip.pressed(); };
    addEventListener('focus', front);
    addEventListener('blur', away);
    addEventListener('pointerdown', click, true);
    return () => { removeEventListener('focus', front); removeEventListener('blur', away); removeEventListener('pointerdown', click, true); if (status) status.onchange = null; };
  });
  // The keys down on the computer (see held-keys.js), let go when the page
  // loses focus or is hidden, or stops controlling: their releases would
  // never come, and a held Alt or Win makes every key after it a shortcut.
  const held = heldKeys((sym, code) => send({ t: 'k', sym, code, down: false }));
  function letGo() {
    paster.cancel();
    held.letGo();
    kbHeld.clear();
  }
  $effect(() => {
    const hidden = () => { if (document.hidden) letGo(); };
    addEventListener('blur', letGo);
    document.addEventListener('visibilitychange', hidden);
    return () => { removeEventListener('blur', letGo); document.removeEventListener('visibilitychange', hidden); };
  });
  // Only watching from here on: what's held is let go first (its release
  // would be dropped), and a captured mouse is yours again.
  function watchOnly(on) {
    if (on) { letGo(); releaseMouse(); }
    viewOnly = on;
    say(on ? t('sessionViewOnlyOn') : t('sessionViewOnlyOff'));
  }

  // Typing from the phone's keyboard (see soft-keyboard.js). Over RDP a
  // character goes as the keys that type it on the computer's layout, paced,
  // and as Unicode only when the layout has no key for it (KDE's remote
  // desktop ignores Unicode); over VNC as its keysym.
  const rdp = $derived(host?.protocol === 'rdp');
  // The host's layout for this session, or a guess from the browser's language.
  const layoutNow = () => LAYOUTS[(creds?.options ?? options)?.layout] ?? guessLayout();
  const sendKey = (sym, code, down) => send({ t: 'k', sym, code, down });
  const releaseAgain = (code) => () => send({ t: 'k', sym: 0, code, down: false, again: true });
  // The keys behind a character for a shortcut (Ctrl and a letter is a key,
  // not text: Ctrl plus a Unicode "c" does nothing on Windows).
  const PUNCT = { '-': 'Minus', '=': 'Equal', '[': 'BracketLeft', ']': 'BracketRight', ';': 'Semicolon', "'": 'Quote', '`': 'Backquote', '\\': 'Backslash', ',': 'Comma', '.': 'Period', '/': 'Slash', ' ': 'Space' };
  function shortcutCode(ch) {
    if (/^[a-z]$/i.test(ch)) return `Key${ch.toUpperCase()}`;
    if (/^[0-9]$/.test(ch)) return `Digit${ch}`;
    return PUNCT[ch] ?? null;
  }
  function typeText(text) {
    if (viewOnly) return;
    for (const ch of text) {
      if (ch === '\t') { press('Tab', 'Tab'); continue; }
      const code = Object.values(mods).some(Boolean) ? shortcutCode(ch) : null;
      if (code) { press(ch, code); continue; }
      const cp = ch.codePointAt(0);
      if (cp < 0x20 || cp === 0x7f) continue;
      const sym = keysym({ key: ch });
      if (!rdp) { sendKey(sym, 0, true); sendKey(sym, 0, false); continue; }
      const stroke = strokeFor(layoutNow(), cp);
      if (!stroke) { pacer.tap(() => sendKey(sym, 0, true), () => sendKey(sym, 0, false)); continue; }
      const held = [...(stroke.altGr ? [[0xffea, ALT_GR]] : []), ...(stroke.shift ? [[0xffe1, SHIFT]] : [])];
      for (const [s, c] of held) pacer.add(() => sendKey(s, c, true));
      pacer.tap(() => sendKey(sym, stroke.code, true), () => sendKey(sym, stroke.code, false), releaseAgain(stroke.code));
      for (const [s, c] of held.reverse()) pacer.add(() => sendKey(s, c, false), { then: releaseAgain(c) });
    }
  }
  // Keys from the phone's keyboard field. Most phone keyboards only change
  // the text (their keys arrive as 229, "Unidentified"), which the diff
  // takes; a key that does say what it is goes as that key, a character as
  // text. A hardware keyboard's shortcuts (Ctrl+C) go as real keys.
  const kbHeld = new Set();
  function kbKey(e, down) {
    if (e.isComposing || e.keyCode === 229 || e.key === 'Unidentified' || e.key === 'Process' || e.key === 'Dead') return;
    const id = e.code || e.key;
    if (!down) {
      e.preventDefault();
      if (kbHeld.delete(id)) key(e, false);
      return;
    }
    // The keyboard's own Shift: the characters already carry their case.
    if (e.key === 'Shift' || e.key === 'CapsLock') return;
    if (toolbarChord(e) && pictured) { e.preventDefault(); barFromKeys(); return; }
    if (cadChord(e) && pictured) { e.preventDefault(); if (!viewOnly) ctrlAltDel(); return; }
    // AltGr's characters (Ctrl+Alt to Windows) are text, taken from the
    // field; so are Option's on a Mac or an iPad's keyboard (@, the euro
    // sign and brackets on German and French layouts), where Option is that
    // key and not an Alt shortcut.
    if ([...e.key].length === 1 && (e.getModifierState?.('AltGraph') || (apple && e.altKey && !e.ctrlKey && !e.metaKey))) return;
    if (e.ctrlKey || e.altKey || e.metaKey || ['Control', 'Alt', 'Meta', 'AltGraph', 'OS'].includes(e.key)) {
      kbHeld.add(id);
      key(e, true);
      return;
    }
    e.preventDefault();
    if ([...e.key].length === 1) { typeText(e.key); return; }
    if (scancode({ code: e.key })) press(e.key, e.key);
    else if (scancode(e)) press(e.key, e.code);
  }
  // Shows or hides the phone's keyboard (and the key row with it).
  function toggleKeyboard() {
    if (!kbEl) return;
    if (kbUp) {
      kbEl.blur();
      canvas?.focus({ preventScroll: true });
      return;
    }
    // Focused but put away (the system's back gesture): ask again.
    if (kbFocused) kbEl.blur();
    kbEl.focus({ preventScroll: true });
    keysOpen = true;
  }
  $effect(() => {
    if (!kbEl) return;
    return captureKeyboard(kbEl, {
      onText: typeText,
      onBackspace: () => press('Backspace', 'Backspace'),
      onEnter: () => press('Enter', 'Enter'),
    });
  });
  // How much the phone's keyboard covers, so the key row and the desktop sit
  // above it: browsers lay it over the page and shrink only the visible part.
  $effect(() => {
    const vv = window.visualViewport;
    if (!vv) return;
    const update = () => {
      if (!kbFocused) baseHeight = Math.max(window.innerHeight, vv.height);
      kbShrink = Math.max(0, baseHeight - vv.height);
      kbOverlay = kbFocused ? Math.max(0, Math.round(window.innerHeight - vv.height - vv.offsetTop)) : 0;
      kbTop = kbFocused ? Math.max(0, Math.round(vv.offsetTop)) : 0;
    };
    update();
    vv.addEventListener('resize', update);
    vv.addEventListener('scroll', update);
    return () => { vv.removeEventListener('resize', update); vv.removeEventListener('scroll', update); };
  });
  function kbFocus(on) {
    kbFocused = on;
    if (!on) {
      kbOverlay = 0;
      kbTop = 0;
      // The window is back to its size: the desktop follows if it changed.
      clearTimeout(resizeTimer);
      resizeTimer = setTimeout(requestSize, 500);
    }
  }
  // The browser's paste: Ctrl+V's (the text goes to the computer's
  // clipboard, then V is pressed there), or one made another way (the
  // browser's menu, a phone's keyboard), which only puts it there.
  function paste(e) {
    const text = e.clipboardData?.getData('text') ?? '';
    if (viewOnly) return;
    e.preventDefault();
    if (!paster.pasted(text)) toComputer(text);
  }
  // Wherever the browser sends Ctrl+V's paste while the desktop has the keys.
  $effect(() => {
    const onPaste = (e) => { if (paster.busy && !e.defaultPrevented) paste(e); };
    document.addEventListener('paste', onPaste);
    return () => document.removeEventListener('paste', onPaste);
  });
  function say(text, ms = 4000) {
    notice = text;
    clearTimeout(noticeTimer);
    noticeTimer = setTimeout(() => (notice = ''), ms);
  }
  // The keys a phone's keyboard hasn't got, sent as a real keyboard would.
  const MODS = { ctrl: ['Control', 'ControlLeft'], alt: ['Alt', 'AltLeft'], shift: ['Shift', 'ShiftLeft'], meta: ['Meta', 'MetaLeft'] };
  const fake = (key, code) => ({ key, code, location: /Left$/.test(code) ? 1 : 0 });
  function press(key, code) {
    if (viewOnly) return;
    const on = Object.keys(MODS).filter((m) => mods[m]);
    const go = (k, c, down) => () => { const ev = fake(k, c); send({ t: 'k', sym: keysym(ev), code: scancode(ev), down }); };
    const sc = (c) => scancode({ code: c });
    if (rdp) {
      // One at a time, held as a finger holds it (see key-pacer.js).
      for (const m of on) pacer.add(go(...MODS[m], true));
      pacer.tap(go(key, code, true), go(key, code, false), sc(code) ? releaseAgain(sc(code)) : null);
      for (const m of on.reverse()) pacer.add(go(...MODS[m], false), { then: releaseAgain(sc(MODS[m][1])) });
    } else {
      for (const m of on) go(...MODS[m], true)();
      go(key, code, true)(); go(key, code, false)();
      for (const m of on.reverse()) go(...MODS[m], false)();
    }
    mods = { ctrl: false, alt: false, shift: false, meta: false };
    refocus();
  }
  // Back to where typing goes: the phone's keyboard if it's up, else the desktop.
  function refocus() {
    if (kbFocused) kbEl?.focus({ preventScroll: true });
    else canvas?.focus({ preventScroll: true });
  }
  // In the app's order and groups (key_bar.dart); the modifiers go between
  // the first two.
  // The system key as the computer calls it: Win, Cmd or Super (Win for an
  // RDP host that hasn't said, as most are Windows), as the app's.
  const metaLabel = $derived.by(() => {
    const os = host?.options?.os?.id;
    return os === 'windows' ? 'Win' : os === 'macos' ? 'Cmd' : os ? 'Super' : host?.protocol === 'vnc' ? 'Super' : 'Win';
  });
  const KEYS = [
    [[t('keyCapEsc'), 'Escape', 'Escape'], [t('keyCapTab'), 'Tab', 'Tab']],
    [['@arrow-fat-left', 'ArrowLeft', 'ArrowLeft', t('keyLeft')], ['@arrow-fat-up', 'ArrowUp', 'ArrowUp', t('keyUp')], ['@arrow-fat-down', 'ArrowDown', 'ArrowDown', t('keyDown')], ['@arrow-fat-right', 'ArrowRight', 'ArrowRight', t('keyRight')]],
    [[t('keyCapHome'), 'Home', 'Home'], [t('keyCapEnd'), 'End', 'End'], [t('keyCapPageUp'), 'PageUp', 'PageUp'], [t('keyCapPageDown'), 'PageDown', 'PageDown'], [t('keyCapInsert'), 'Insert', 'Insert'], [t('keyCapDelete'), 'Delete', 'Delete']],
    Array.from({ length: 12 }, (_, i) => [t('keyCapFunction', { number: i + 1 }), `F${i + 1}`, `F${i + 1}`]),
    [[t('keyCapPrintScreen'), 'PrintScreen', 'PrintScreen']],
  ];
  async function fullscreen() {
    try {
      if (document.fullscreenElement) await document.exitFullscreen();
      else {
        await viewerEl.requestFullscreen();
        // Alt+Tab, the Windows key and Ctrl+W go to the computer, not the browser.
        // Said, with the way out, as the viewer's and the app's do.
        if (navigator.keyboard?.lock) {
          try { await navigator.keyboard.lock(); say(t('sessionFullScreenKeys', { host: host?.label ?? '' }), 6000); } catch {}
        }
      }
    } catch (e) { say(t('sessionFullScreenFailed', { error: e?.message || e })); }
  }
  function screenshot() {
    canvas?.toBlob((b) => {
      if (!b) return;
      shutterFlash(canvas);
      const a = document.createElement('a');
      a.href = URL.createObjectURL(b);
      a.download = `${host?.label ?? 'desktop'} ${new Date().toISOString().slice(0, 19).replace(/[:T]/g, '-')}.png`;
      a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 4000);
      say(t('sessionScreenshotDownloaded'));
    });
  }
  async function sendMyClipboard() {
    try {
      const text = await navigator.clipboard.readText();
      if (text) { if (toComputer(text)) say(t('sessionClipboardSent')); }
      else say(t('sessionClipboardEmpty'));
    } catch { say(t('sessionClipboardBlocked')); }
  }
  // Type Clipboard Text, as the app's: for places the clipboard can't reach
  // (a sign-in screen, a password prompt), the text is typed, not pasted.
  async function typeClipboard() {
    let text = '';
    try { text = await navigator.clipboard.readText(); } catch { say(t('sessionClipboardBlocked')); return; }
    if (!text) { say(t('sessionNoClipboardText')); return; }
    mods = { ctrl: false, alt: false, shift: false, meta: false };
    for (const part of text.replace(/\r/g, '').split(/(\n)/)) {
      if (part === '\n') press('Enter', 'Enter');
      else if (part) typeText(part);
    }
  }
  // Browse Files, as the app's: the machine's files over SSH (its saved SSH
  // host, else SSH on the same address), in a tab of their own beside this
  // one, the desktop staying as it is.
  // The saved hosts, asked for once the desktop is up, so the new tab opens
  // in the click (a browser blocks one opened later).
  let hostList = null;
  const loadHostList = () => api('GET', '/hosts').then((r) => (hostList = r.hosts ?? [])).catch(() => []);
  async function browseFiles() {
    const hosts = hostList ?? (await loadHostList());
    const target = filesHostFor(hosts, host);
    window.open(`/hosts/${target.id}/files`, '_blank', 'noopener');
  }
  // Send Files: to the session's shared drive (the Periscope drive on the
  // computer), one after another, the panel showing them arrive and those
  // waiting their turn, each with its Cancel (as the file browser's rows).
  let sendQueue = $state([]);
  const forgetSending = watchTransfers(() => !!sending || sendQueue.length > 0);
  onDestroy(() => { forgetSending(); sendQueue = []; sendingStop?.(); });
  // The name each goes under: its own, or Keep Both's (see below).
  const sendNames = new WeakMap();
  // A file of the same name already in the drive (the computer may have put
  // it there) is asked about first, as everywhere files are sent, the app's
  // Shared Files too: Skip, Keep Both or Replace. Never replaced unasked.
  let conflict = $state(null);
  let asked = 0;
  const askConflict = (q) => new Promise((done) => { conflict?.done(null); conflict = { ...q, n: ++asked, rest: false, done }; });
  function answerConflict(n, choice) {
    const c = conflict;
    if (!c || c.n !== n) return;
    conflict = null;
    c.done(choice ? { choice, rest: c.rest } : null);
  }
  async function sendFiles(list) {
    const picked = [...(list ?? [])];
    if (!picked.length || !drive) return;
    if (!filesOpen) toggleFiles();
    await loadFiles();
    // What's there, and what's on its way there already.
    const taken = folderNames([...files, ...(sending ? [sending] : []), ...sendQueue.map((f) => ({ name: sendNames.get(f) ?? f.name }))]);
    const conflicts = uploadConflicts(askConflict);
    const going = [];
    for (const [i, file] of picked.entries()) {
      const name = await conflicts.nameFor(file.name, taken, picked.slice(i + 1).some((f) => taken.has(f.name)));
      if (name == null) continue;
      if (name !== file.name) sendNames.set(file, name);
      going.push(file);
    }
    if (conflicts.skipped) say(t('filesSkipped', { count: conflicts.skipped }));
    if (!going.length || !drive) return;
    const idle = !sending && !sendQueue.length;
    sendQueue.push(...going);
    if (idle) sendNext(0);
  }
  function unqueue(file) {
    sendQueue = sendQueue.filter((f) => f !== file);
  }
  function sendNext(done) {
    const file = sendQueue.shift();
    if (!file) {
      if (done) say(t('sessionFilesSentToDrive', { count: done }));
      return;
    }
    sendFile([file], (ok) => sendNext(done + (ok ? 1 : 0)));
  }
  async function copyRemote() {
    try { await navigator.clipboard.writeText(clipboardText); clip.blurred(); say(t('sessionCopied')); } catch { say(t('sessionBrowserRefused')); }
  }
  function startRecording() {
    if (!canvas || typeof MediaRecorder === 'undefined') { say(t('sessionCantRecord')); return; }
    try {
      const stream = canvas.captureStream(30);
      if (audio) { recDest = audio.createMediaStreamDestination(); recDest.stream.getAudioTracks().forEach((t) => stream.addTrack(t)); }
      const type = ['video/webm;codecs=vp9', 'video/webm;codecs=vp8', 'video/webm'].find((m) => MediaRecorder.isTypeSupported(m));
      const chunks = [];
      recorder = new MediaRecorder(stream, { mimeType: type, videoBitsPerSecond: 4_000_000 });
      recorder.ondataavailable = (e) => e.data.size && chunks.push(e.data);
      const name = `${host?.label ?? 'desktop'} ${new Date().toISOString().slice(0, 19).replace(/[:T]/g, '-')}.webm`;
      recorder.onstop = () => {
        const blob = new Blob(chunks, { type: 'video/webm' });
        const a = document.createElement('a');
        a.href = URL.createObjectURL(blob);
        a.download = name;
        a.click();
        setTimeout(() => URL.revokeObjectURL(a.href), 10000);
      };
      recorder.start(1000);
      recStart = Date.now();
      recording = true;
      recTick = setInterval(() => { const s = Math.floor((Date.now() - recStart) / 1000); recElapsed = `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`; }, 500);
      say(t('sessionRecording'));
    } catch (e) { say(t('sessionRecordingFailed', { error: e?.message || e })); }
  }
  function stopRecording() {
    clearInterval(recTick);
    try { if (recorder && recorder.state !== 'inactive') recorder.stop(); } catch {}
    recorder = null; recDest = null; recording = false;
  }
  async function pip() {
    try {
      if (document.pictureInPictureElement) { await document.exitPictureInPicture(); return; }
      if (!pipVideo) { pipVideo = document.createElement('video'); pipVideo.muted = true; pipVideo.srcObject = canvas.captureStream(30); }
      await pipVideo.play();
      await pipVideo.requestPictureInPicture();
    } catch (e) { say(t('sessionPipFailed', { error: e?.message || e })); }
  }
  $effect(() => {
    const changed = () => { isFull = !!document.fullscreenElement; if (!isFull) { try { navigator.keyboard?.unlock?.(); } catch {} } };
    document.addEventListener('fullscreenchange', changed);
    return () => document.removeEventListener('fullscreenchange', changed);
  });
  function ctrlAltDel() {
    const keys = [[0x1d, 0xffe3], [0x38, 0xffe9], [0xe053, 0xffff]];
    if (rdp) {
      // One at a time over RDP, as every other key this page presses for
      // you (see key-pacer.js): six at once can reach KDE's desktop out of
      // order and leave Ctrl or Alt held.
      for (const [code, sym] of keys) pacer.add(() => sendKey(sym, code, true), { after: 45 });
      for (const [code, sym] of [...keys].reverse()) pacer.add(() => sendKey(sym, code, false), { then: releaseAgain(code) });
    } else {
      for (const [code, sym] of keys) sendKey(sym, code, true);
      for (const [code, sym] of [...keys].reverse()) sendKey(sym, code, false);
    }
    refocus();
  }
  // Opened from its card: the form, or the screen, is where the lens grows to.
  const arriving = claimArrival();
  const lensHere = $derived(arriving && arrival.live);
</script>

{#if stage === 'form'}
  <header class="head">
    <button class="link tall-hit" type="button" onclick={() => { close(); onBack(); }}>&larr; {t('navHosts')}</button>
    <h1>{host?.label ?? t('settingsRemoteDesktop')}</h1>
    {#if host}<span class="muted">{endpoint}</span>{/if}
  </header>
{/if}

{#if conflict}
  {#key conflict.n}
    <Modal title={t('filesConflictTitle')} onClose={() => answerConflict(conflict?.n, null)}>
      {#snippet children()}
        <p class="muted">{conflict.canReplace ? t('filesConflictBody', { host: t('sessionSharedFiles'), name: conflict.name, other: conflict.other }) : t('filesConflictBodyFolder', { host: t('sessionSharedFiles'), name: conflict.name, other: conflict.other })}</p>
        {#if conflict.more}<label class="rest"><input type="checkbox" bind:checked={conflict.rest}>{t('filesConflictRest')}</label>{/if}
      {/snippet}
      {#snippet footer()}
        <button class="button text" type="button" onclick={() => answerConflict(conflict.n, 'skip')}>{t('filesSkip')}</button>
        <button class="button text" type="button" onclick={() => answerConflict(conflict.n, 'keepBoth')}>{t('filesKeepBoth')}</button>
        {#if conflict.canReplace}<button class="button danger" type="button" onclick={() => answerConflict(conflict.n, 'replace')}>{t('filesReplace')}</button>{/if}
      {/snippet}
    </Modal>
  {/key}
{/if}
{#if stage === 'form' && host}
  <form class="card" onsubmit={(e) => { e.preventDefault(); connect(null); }}
    data-lens={lensHere ? '' : undefined} style:view-transition-name={lensHere ? 'lens' : null}>
    {#if ask}
      <HostKeyAsk certificate ask={{ ...ask, changed: ask.changed ?? host.trusted }} endpoint={`${host.address}:${host.port}`}
        onTrust={(fp) => connect(fp)} onDistrust={() => (ask = null)} />
    {/if}
    <div class="field"><label for="s-user">{host.protocol === 'vnc' ? t('editorVncUsername') : t('editorUsername')}</label><input id="s-user" bind:value={username} autocapitalize="off" autocomplete="off"></div>
    <div class="field"><label for="s-pass">{t('editorPassword')}</label><PasswordInput id="s-pass" bind:value={password} autocomplete="off" /></div>
    {#if host.protocol === 'rdp'}
      <div class="field"><label for="s-domain">{t('sessionDomainOptional')}</label><input id="s-domain" bind:value={domain} autocapitalize="off" autocomplete="off"></div>
      <div class="field"><label for="s-auth">{t('editorAuth')}</label>
        <Select id="s-auth" value={auth} onchange={(v) => (auth = v)}
          options={[{ value: 'auto', label: t('commonAutomatic') }, { value: 'tls', label: t('editorAuthTls') }, { value: 'nla', label: t('editorAuthNla') }]} />
        <span class="hint">{t('sessionAuthHint')}</span></div>
    {/if}
    {#if host.protocol === 'rdp' && options.gateway}
      <div class="field"><label for="s-gwpass">{t('editorGatewayPassword')}</label><PasswordInput id="s-gwpass" bind:value={gatewayPassword} autocomplete="off" /></div>
    {/if}
    <DisplayOptions bind:value={options} rdp={host.protocol === 'rdp'} serverSize={host.protocol === 'vnc'} />
    {#if host.protocol === 'rdp'}
      <label class="check"><input type="checkbox" bind:checked={useDrive}> {t('sessionSharedFiles')} <span class="muted small">{t('sessionSharedFilesHint')}</span></label>
    {/if}
    <span class="muted small">{t('sessionNothingKept')}</span>
    {#if error}<p class="error" role="alert">{error}</p>{/if}
    <div class="row"><button class="button primary">{t('commonConnect')}</button>{#if error && host?.mine && host.options?.mac}<button class="button" type="button" onclick={() => (waking = true)}><Icon name="lightning" size={16} />{t('hostsWakeAndConnect')}</button>{/if}</div>
  </form>
{/if}

{#if stage === 'form' && !host}
  <div class="host-load">
    {#if error}
      <LoadError {error} onRetry={loadHost} />
    {:else}
      <Spinner center />
    {/if}
  </div>
{/if}

{#if host && (stage === 'ended' || stage === 'failed')}
  <SessionState kind={stage} name={host.label} detail={error || (stage === 'ended' ? t('sessionEndedDetail') : '')} {technical} picture={lastPicture} os={hostOs}
    onBack={() => { close(); onBack(); }} backLabel={t('sessionBackToComputers')} onRetry={again}
    onWake={asleep && host.mine && host.options?.mac ? () => { close(); refill(); stage = 'form'; waking = true; } : null}
    onEdit={() => { close(); stage = 'form'; }} editLabel={t('sessionChangeSignIn')} />
{/if}

<div class="viewer" class:on={stage === 'screen' || stage === 'connecting'} bind:this={viewerEl} role="presentation"
  data-lens={lensHere && stage !== 'form' ? '' : undefined} style:view-transition-name={lensHere && stage !== 'form' ? 'lens' : null}
  style:top={kbTop ? `${kbTop}px` : null} style:bottom={kbOverlay ? `${kbOverlay}px` : null}>
  <!-- Takes the phone's keyboard: in the viewer, but not seen or touched. -->
  <input type="file" multiple hidden bind:this={sendInput} onchange={(e) => { sendFiles(e.currentTarget.files); e.currentTarget.value = ''; }}>
  <textarea class="kb-capture" bind:this={kbEl} aria-label={t('sessionTypeOnComputer')} tabindex="-1" rows="1"
    inputmode="text" autocapitalize="off" autocomplete="off" autocorrect="off" spellcheck="false" enterkeyhint="send"
    onfocus={() => kbFocus(true)} onblur={() => { letGo(); kbFocus(false); }}
    onkeydown={(e) => kbKey(e, true)} onkeyup={(e) => kbKey(e, false)} onpaste={paste}></textarea>
  <div class="holder" bind:this={holder} role="presentation"
    onpointerdown={pointerDown} onpointermove={pointerMove} onpointerup={pointerUp} onpointercancel={pointerUp}
    onpointerleave={(e) => { if (!barUnder(e.relatedTarget)) edgeAt = null; }} oncontextmenu={(e) => e.preventDefault()}>
    <canvas
      bind:this={canvas}
      tabindex="0"
      aria-label={t('settingsRemoteDesktop')}
      class:hidden={stage !== 'screen'}
      class:view-only={viewOnly}
      class:stale={reconnecting}
      style:left="{shown.x}px" style:top="{shown.y}px" style:width="{shown.width}px" style:height="{shown.height}px"
      onwheel={wheel}
      onkeydown={(e) => key(e, true)}
      onkeyup={(e) => key(e, false)}
      onblur={letGo}
      onpaste={paste}
    ></canvas>
    {#if stage === 'screen' && size.width && ((touchy && touchMode === 'trackpad' && !viewOnly && !mouseNow) || mouseCaptured)}
      <!-- The trackpad cursor, and a captured mouse's: the computer's
           pointer picture, or an arrow. -->
      {#if cursorShape}
        <img class="cursor" src={cursorShape.url} alt="" width={cursorShape.w} height={cursorShape.h}
          style:left="{cursorAt.x - cursorShape.hx}px" style:top="{cursorAt.y - cursorShape.hy}px">
      {:else}
        <!-- One arrow on every side (design/cursor.json). -->
        <svg class="cursor" width={ARROW.width} height={ARROW.height} viewBox="0 0 {ARROW.width} {ARROW.height}" aria-hidden="true"
          style:left="{cursorAt.x - ARROW.hotX}px" style:top="{cursorAt.y - ARROW.hotY}px">
          <path d={ARROW.d} fill={ARROW.fill} stroke={ARROW.edge} stroke-width={ARROW.edgeWidth} stroke-linejoin="round" />
        </svg>
      {/if}
    {/if}
    {#if loupe && loupeBox}
      <div class="loupe" style:left="{loupeBox.left}px" style:top="{loupeBox.top}px" aria-hidden="true"><canvas bind:this={loupeCanvas}></canvas></div>
    {/if}
  </div>
  {#if stage === 'connecting' || (stage === 'screen' && !pictured)}
    <SessionState kind="connecting" name={host?.label ?? ''} {endpoint} picture={lastPicture} os={hostOs}
      status={stage === 'screen' ? t('sessionStageFirstPicture') : signingIn ? t('sessionStageSigningIn') : t('sessionStageConnecting')}
      onCancel={() => { close(); stage = 'form'; }} />
  {/if}
  {#snippet micButton()}
    <!-- The browser's own (the app sends it all session long): on and off here. -->
    <button class="icon" type="button" title={micError || (micMuted ? t('sessionMicMuted') : micOn ? t('sessionMicOn') : t('sessionMicWaiting'))} aria-label={t('settingsMicrophone')} aria-pressed={micOn && !micMuted}
      onclick={() => { micMuted = !micMuted; }}><Icon name={micMuted || !micOn ? 'microphone-slash' : 'microphone'} size={22} /></button>
  {/snippet}
  {#if stage === 'screen' && pictured}
    <button class="tab" type="button" aria-label={barOpen ? t('sessionHideToolbar') : t('sessionShowToolbar')} aria-expanded={barOpen}
      onpointerenter={(e) => { if (e.pointerType === 'mouse') openBar(); }}
      onpointermove={barEdgeMove}
      onpointerleave={(e) => { barEdgeLeave(e); if (barOpen && !menuOpen) barLater(); }}
      onclick={() => { if (barOpen) closeBar(); else openBar(); backToDesktop(); }}></button>
    {#if barOpen}
      <div class="bar" class:touch={coarse} role="toolbar" aria-label={t('settingsRemoteDesktop')} bind:this={barEl} use:barEvents use:afterPress transition:barSlide>
        <!-- One order across the app, the viewer and the web console: the
             computer's name, View Only while watching, Touch Mode (touch
             screens), the view (Actual Size, Full Screen), the keyboard and
             Special Keys, Picture-in-Picture, the microphone, then More.
             (This path has no signal or Monitors; those are the agent
             viewer's.) -->
        <span class="host"><i class:live={size.width > 0} aria-hidden="true"></i><span>{host?.label ?? ''}</span></span>
        <span class="divider" aria-hidden="true"></span>
        {#if !wide && micShown && !viewOnly}
          <!-- A phone's one button for the moment: View Only while watching,
               else the microphone, before Special Keys, as the app's. -->
          {@render micButton()}
        {/if}
        {#if viewOnly}
          <button class="icon" type="button" title={t('sessionViewOnlyBadge')} aria-label={t('sessionViewOnlyBadge')} aria-pressed="true"
            onclick={() => watchOnly(false)}><Icon name="eyeglasses" size={22} /></button>
        {/if}
        {#if coarse && wide}
          <button class="icon" type="button" title={touchMode === 'trackpad' ? t('sessionTouchTrackpad') : t('sessionTouchDirect')}
            aria-label={touchMode === 'trackpad' ? t('sessionTouchTrackpad') : t('sessionTouchDirect')} onclick={toggleTouch}>
            <Icon name={touchMode === 'trackpad' ? 'mouse' : 'hand-tap'} size={22} />
          </button>
        {/if}
        {#if wide}
        <button class="icon" type="button" title={shown.fitted ? t('sessionActualSize') : t('sessionFitToWindow')} aria-label={shown.fitted ? t('sessionActualSize') : t('sessionFitToWindow')}
          onclick={toggleZoom}><Icon name={shown.fitted ? 'arrows-in' : 'frame-corners'} size={22} /></button>
        {/if}
        {#if canFull && wide}
          <button class="icon" type="button" title={isFull ? t('sessionExitFullScreen') : t('sessionFullScreen')} aria-label={isFull ? t('sessionExitFullScreen') : t('sessionFullScreen')} onclick={fullscreen}>
            <Icon name={isFull ? 'corners-in' : 'corners-out'} size={22} /></button>
        {/if}
        {#if touchy && !keysOpen && wide}
          <!-- The key row has its own, by the keys. -->
          <button class="icon" type="button" title={kbUp ? t('keyBarHideKeyboard') : t('keyBarShowKeyboard')} aria-label={kbUp ? t('keyBarHideKeyboard') : t('keyBarShowKeyboard')}
            onpointerdown={(e) => e.preventDefault()} onmousedown={(e) => e.preventDefault()}
            onclick={toggleKeyboard}><Icon name={kbUp ? 'keyboard-fill' : 'keyboard'} size={22} /></button>
        {/if}
        <button class="icon" type="button" title={keysOpen ? t('sessionHideKeys') : t('sessionShowKeys')} aria-label={keysOpen ? t('sessionHideKeys') : t('sessionShowKeys')} aria-pressed={keysOpen}
          onpointerdown={(e) => e.preventDefault()} onmousedown={(e) => e.preventDefault()}
          onclick={() => { keysOpen = !keysOpen; refocus(); }}><Icon name="option" size={22} /></button>
        {#if canPip && wide}
          <button class="icon" type="button" title={t('sessionPictureInPicture')} aria-label={t('sessionPictureInPicture')} onclick={pip}><Icon name="picture-in-picture" size={22} /></button>
        {/if}
        {#if micShown && wide}{@render micButton()}{/if}
        <button class="icon" type="button" title={t('commonMore')} aria-label={t('commonMore')} aria-haspopup="menu" aria-expanded={menuOpen} bind:this={moreBtn} onclick={toggleMenu}><Icon name="dots-three-vertical" size={22} /></button>
      </div>
      {#if menuOpen}
        {#if !wide}<div class="scrim" aria-hidden="true" out:sheetGone|global={{ scrim: true }} style:bottom="{keysOpen ? kbBarHeight : 0}px" onpointerdown={(e) => { e.preventDefault(); menuOpen = false; }}></div>{/if}
        <div class="menu" class:sheet={!wide} out:sheetGone|global={{ scrim: false }} role="menu" tabindex="-1" aria-label={t('commonMore')} style:top={wide && menuAt ? `${menuAt.top}px` : null} style:right={wide && menuAt ? `${menuAt.right}px` : null}
          style:--kb="{keysOpen ? kbBarHeight : 0}px"
          use:menuKeys={{ onClose: () => (menuOpen = false), trigger: moreBtn, back: kbUp ? kbEl : canvas }} use:afterPress>
          {#if !wide}
            <!-- On a phone, what the bar leaves out, in the wide bar's order
                 (the view, then input), as the app's and the viewer's. -->
            {#if coarse}
              <button class="item" role="menuitem" type="button" onclick={() => { menuOpen = false; toggleTouch(); }}>
                <Icon name={touchMode === 'trackpad' ? 'hand-tap' : 'mouse'} size={20} />{touchMode === 'trackpad' ? t('sessionTouchDirect') : t('sessionTouchTrackpad')}</button>
            {/if}
            <button class="item" role="menuitem" type="button" onclick={() => { menuOpen = false; toggleZoom(); }}>
              <Icon name={shown.fitted ? 'arrows-in' : 'frame-corners'} size={20} />{shown.fitted ? t('sessionActualSize') : t('sessionFitToWindow')}</button>
            {#if canFull}
              <button class="item" role="menuitem" type="button" onclick={() => { menuOpen = false; fullscreen(); }}>
                <Icon name={isFull ? 'corners-in' : 'corners-out'} size={20} />{isFull ? t('sessionExitFullScreen') : t('sessionFullScreen')}</button>
            {/if}
            {#if touchy && !keysOpen}
              <button class="item" role="menuitem" type="button" onpointerdown={(e) => e.preventDefault()} onmousedown={(e) => e.preventDefault()}
                onclick={() => { menuOpen = false; toggleKeyboard(); }}><Icon name="keyboard" size={20} />{kbUp ? t('keyBarHideKeyboard') : t('keyBarShowKeyboard')}</button>
            {/if}
            {#if canPip}<button class="item" role="menuitem" type="button" onclick={() => { menuOpen = false; pip(); }}><Icon name="picture-in-picture" size={20} />{t('sessionPictureInPicture')}</button>{/if}
            {#if micShown && viewOnly}
              <button class="item" role="menuitem" type="button" onclick={() => { menuOpen = false; micMuted = !micMuted; }}>
                <Icon name={micMuted || !micOn ? 'microphone-slash' : 'microphone'} size={20} />{micMuted ? t('sessionUnmuteMicrophone') : t('sessionMuteMicrophone')}</button>
            {/if}
            <hr>
          {/if}
          <!-- In the app's groups: keys, files, what you see, the machine,
               and leaving. -->
          <button class="item" role="menuitem" type="button" onclick={() => { menuOpen = false; watchOnly(!viewOnly); }}>
            <Icon name={viewOnly ? 'hand-grabbing' : 'eyeglasses'} size={20} />{viewOnly ? t('sessionTakeControl') : t('sessionViewOnly')}</button>
          {#if canCapture && !viewOnly}
            <button class="item" role="menuitem" type="button" onclick={() => { menuOpen = false; mouseCaptured ? releaseMouse() : captureMouse(); }}>
              <Icon name="crosshair" size={20} />{mouseCaptured ? t('sessionReleaseMouse') : t('sessionCaptureMouse')}</button>
          {/if}
          <!-- Keys that would go nowhere while only watching. -->
          {#if !viewOnly}
            <button class="item" role="menuitem" type="button" onclick={() => { ctrlAltDel(); menuOpen = false; }}><Icon name="control" size={20} />{t('sessionCtrlAltDel')}</button>
            <!-- Reading the clipboard needs a secure page (HTTPS). -->
            {#if navigator.clipboard?.readText}
              <button class="item" role="menuitem" type="button" onclick={() => { menuOpen = false; typeClipboard(); }}><Icon name="clipboard-text" size={20} />{t('sessionTypeClipboard')}</button>
            {/if}
            <button class="item" role="menuitem" type="button" onclick={() => { sendMyClipboard(); menuOpen = false; }}><Icon name="share-fat" size={20} />{t('sessionSendMyClipboard')}</button>
          {/if}
          {#if clipboardText}<button class="item" role="menuitem" type="button" onclick={() => { copyRemote(); menuOpen = false; }}><Icon name="copy" size={20} />{t('sessionCopyRemoteClipboard')}</button>{/if}
          <hr>
          <!-- Send Files where the computer has the session's drive to take
               them; the machine's files over SSH; the drive itself. -->
          {#if drive && !viewOnly}
            <button class="item" role="menuitem" type="button" onclick={() => { menuOpen = false; sendInput?.click(); }}><Icon name="upload-simple" size={20} />{t('fileClipSendFiles')}</button>
          {/if}
          <button class="item" role="menuitem" type="button" onclick={() => { menuOpen = false; browseFiles(); }}><Icon name="folder-open" size={20} />{t('hostCardBrowseFiles')}</button>
          {#if drive}
            <button class="item" role="menuitem" type="button" onclick={() => { toggleFiles(); menuOpen = false; }}><Icon name="folder-user" size={20} />{t('sessionSharedFiles')}</button>
          {/if}
          <hr>
          {#if host?.protocol === 'rdp'}
            <button class="item" role="menuitem" type="button" onclick={() => { muted = !muted; audio?.resume?.(); menuOpen = false; }}>
              <Icon name={muted ? 'speaker-high' : 'speaker-slash'} size={20} />{muted ? t('sessionUnmute') : t('sessionMute')}</button>
          {/if}
          <button class="item" role="menuitem" type="button" onclick={() => { screenshot(); menuOpen = false; }}><Icon name="camera" size={20} />{t('sessionSaveScreenshot')}</button>
          <button class="item" role="menuitem" type="button" onclick={() => { menuOpen = false; recording ? stopRecording() : startRecording(); }}><Icon name={recording ? 'video-camera-slash' : 'video-camera'} size={20} />{recording ? t('sessionStopRecording') : t('sessionRecordSession')}</button>
          <button class="item" role="menuitem" type="button" onclick={() => { showStats(!statsOn); menuOpen = false; }}><Icon name={statsOn ? 'chart-line-up-fill' : 'chart-line-up'} size={20} />{statsOn ? t('statsHide') : t('statsShow')}</button>
          <button class="item" role="menuitem" type="button" onclick={() => { info = true; menuOpen = false; }}><Icon name="article" size={20} />{t('sessionInfoTitle')}</button>
          <hr>
          {#if !host?.temporary}
            <!-- Sleep, Restart, Shut Down: over SSH to the same machine. -->
            <button class="item" role="menuitem" type="button" onclick={() => { menuOpen = false; releaseMouse(); powerOpen = true; }}><Icon name="plug-charging" size={20} />{t('powerMenu')}</button>
            <hr>
          {/if}
          <!-- As the app's: the session ends and the computers are back. -->
          <button class="item" role="menuitem" type="button" onclick={() => { menuOpen = false; disconnect(); }}><Icon name="plugs" size={20} />{t('commonDisconnect')}</button>
        </div>
      {/if}
    {/if}
    {#if recording}<div class="rec" role="status"><i aria-hidden="true"></i>{t('sessionRecordingBadge', { time: recElapsed })}</div>{/if}
    {#if map}
      <div class="minimap" class:on={mapShown} role="img" aria-label={t('sessionMinimap')} style:width="{map.width}px" style:height="{map.height}px"
        onpointerdown={mapDown} onpointermove={mapDrag}>
        <canvas bind:this={mapCanvas} aria-hidden="true"></canvas>
        <i class="seen" style:left="{map.box.x}px" style:top="{map.box.y}px" style:width="{map.box.width}px" style:height="{map.box.height}px"></i>
      </div>
    {/if}
    {#if statsOn && size.width}
      {@const now = statsHistory.at(-1)}
      <!-- Performance, as the app's overlay: frames a second with a half
           minute's trace, bandwidth, and the picture's size. -->
      <div class="perf" class:below-rec={recording} role="group" aria-label={t('statsTitle')}>
        <div class="perf-row">
          <div class="cell"><span class="k">{t('statsFps')}</span><span class="v">{now ? now.fps : '–'}</span></div>
          <svg class="spark" width="64" height="22" viewBox="0 0 64 22" aria-hidden="true">
            {#if spark}<path d={spark.fill} style="fill: color-mix(in srgb, var(--accent) 18%, transparent)" /><path d={spark.line} fill="none" style="stroke: var(--accent)" stroke-width="1.5" stroke-linejoin="round" />{/if}
          </svg>
        </div>
        <div class="perf-row">
          <div class="cell"><span class="k">{t('statsBandwidth')}</span><span class="v">{now ? kbpsText(now.kbps) : '–'}</span></div>
          <!-- Through the server: this page to it and it to the computer. -->
          <div class="cell"><span class="k">{t('statsLatency')}</span><span class="v"><i class="dot {rttLevel(now?.rtt) ?? ''}" aria-hidden="true"></i>{rttText(now?.rtt)}</span></div>
        </div>
        <span class="k">{size.width}×{size.height}</span>
      </div>
    {/if}
    {#if reconnecting}<Reconnecting attempt={Math.max(1, attempts)} at={retryAt} onCancel={stopRetrying} onNow={retryNow} />{/if}
    {#key notice}{#if notice}<div class="notice" role="status" in:noticeIn out:noticeOut>{notice}</div>{/if}{/key}
    {#if keysOpen}
      <!-- Pressing a key here keeps the phone's keyboard where it is. -->
      <div class="keybar" role="toolbar" aria-label={t('settingsShowKeyBar')} tabindex="-1" bind:offsetHeight={kbBarHeight}
        onpointerdown={(e) => e.preventDefault()} onmousedown={(e) => e.preventDefault()}
        onpointermove={keysEdgeMove} onpointerleave={barEdgeLeave}>
        {#if touchy}
          <button type="button" class="kb" title={kbUp ? t('keyBarHideKeyboard') : t('keyBarShowKeyboard')} aria-label={kbUp ? t('keyBarHideKeyboard') : t('keyBarShowKeyboard')}
            onclick={toggleKeyboard}><Icon name={kbUp ? 'keyboard-fill' : 'keyboard'} size={20} /></button>
          <span class="sep"></span>
        {/if}
        {#each KEYS[0] as [label, k, c] (c)}<button type="button" onclick={() => press(k, c)}>{label}</button>{/each}
        <span class="sep"></span>
        {#each [[t('keyCapCtrl'), 'ctrl'], [t('keyCapAlt'), 'alt'], [t('keyCapShift'), 'shift'], [metaLabel, 'meta']] as [label, m] (m)}
          <button type="button" class:on={mods[m]} aria-pressed={mods[m]} onclick={() => { mods = { ...mods, [m]: !mods[m] }; refocus(); }}>{label}</button>
        {/each}
        {#each KEYS.slice(1) as group, g (g)}
          <span class="sep"></span>
          {#each group as [label, k, c, name] (c)}<button type="button" onclick={() => press(k, c)} aria-label={name} title={name}>{#if label.startsWith('@')}<Icon name={label.slice(1)} size={20} />{:else}{label}{/if}</button>{/each}
        {/each}
        <button type="button" onclick={ctrlAltDel}>{t('keyCapCtrlAltDel')}</button>
      </div>
    {/if}
{#if filesOpen}
  <aside class="files" aria-label={t('sessionSharedFiles')}>
    <div class="files-top">
      <div class="files-head">
        <b>{t('sessionSharedFiles')}</b>
        <span class="muted small">{t('sessionSharedFilesBody')}</span>
      </div>
      <button class="icon" type="button" title={t('sharedRefresh')} aria-label={t('sharedRefresh')} onclick={loadFiles}><Icon name="arrow-clockwise" size={18} /></button>
    </div>
    <label class="button small send"><Icon name="upload-simple" size={16} />{t('fileClipSendFiles')}<input type="file" multiple hidden onchange={(e) => { sendFiles(e.currentTarget.files); e.currentTarget.value = ''; }}></label>
    {#if sending || sendQueue.length}
      <div class="sends">
        {#if sending}<TransferRow name={sending.name} state="going" done={sending.done} total={sending.total} onCancel={() => sendingStop?.()} />{/if}
        {#each sendQueue as f, i (i)}<TransferRow name={sendNames.get(f) ?? f.name} state="waiting" total={f.size} onCancel={() => unqueue(f)} />{/each}
      </div>
    {/if}
    {#if driveError}<span class="error small" role="alert">{driveError}</span>{/if}
    <ul>
      {#each files as f (f.name)}
        <li>
          <Icon name={fileIcon(f.name)} size={20} />
          <span class="shared-name"><span class="shared-title">{f.name}</span><span class="muted small">{rowMeta(f, { bytes, ago: (at) => (at ? ago(at, false) : '') })}</span></span>
          <a class="icon" href="/api/screen-drive/{drive}/file?name={encodeURIComponent(f.name)}" download={f.name} title={t('sharedSave')} aria-label={t('sharedSave')}><Icon name="download-simple" size={18} /></a>
          <button class="icon" type="button" title={t('commonDelete')} aria-label={t('commonDelete')} onclick={() => (deleting = f.name)}><Icon name="trash" size={18} /></button>
        </li>
      {:else}
        <li class="muted empty">{t('sessionSharedFilesEmpty')}</li>
      {/each}
    </ul>
  </aside>
{/if}
{#if deleting}
  <Modal title={t('filesDeleteFileTitle')} onClose={() => (deleting = null)}>
    {#snippet children()}
      <p class="muted">{t('filesDeleteFileBody', { name: deleting, host: t('sessionSharedFiles') })}</p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button danger" type="button" onclick={() => removeFile(deleting, close)}>{t('commonDelete')}</button>
    {/snippet}
  </Modal>
{/if}
  {/if}
</div>

{#if info}
  <Modal title={t('sessionInfoTitle')} onClose={() => (info = false)}>
    {#snippet children(close)}
      <dl class="info">
        <!-- In the app's order: the computer, how it's reached, the picture. -->
        <dt>{t('sessionInfoComputer')}</dt><dd>{host?.label}</dd>
        <dt>{t('sessionInfoProtocol')}</dt><dd>{host?.protocol?.toUpperCase()}</dd>
        <dt>{t('sessionInfoAddress')}</dt><dd>{host?.address}:{host?.port}</dd>
        {#if host?.username}<dt>{t('editorUsername')}</dt><dd>{host.username}</dd>{/if}
        <dt>{t('sessionInfoResolution')}</dt><dd>{size.width} × {size.height}</dd>
        <!-- Screen pixels per computer pixel, as the app's Zoom. -->
        <dt>{t('sessionInfoZoom')}</dt><dd>{Math.round((view.scale || 1) * (typeof devicePixelRatio === 'number' ? devicePixelRatio : 1) * 100)}%</dd>
        <dt>{t('sessionInfoPicture')}</dt><dd>{t('sessionInfoPictureRate', { fps: stats.fps, rate: stats.kbps >= 1000 ? `${(stats.kbps / 1000).toFixed(1)} Mb/s` : `${stats.kbps} kb/s` })}</dd>
        <dt>{t('sessionInfoConnection')}</dt><dd>{host?.protocol === 'rdp' ? t('sessionInfoThroughServerTls') : t('sessionInfoThroughServer')}</dd>
      </dl>
      <div class="row"><button class="button primary" type="button" onclick={close}>{t('commonClose')}</button></div>
    {/snippet}
  </Modal>
{/if}

{#if confirming}
  <DisconnectConfirm host={host?.label ?? ''} onStay={() => (confirming = false)} onDisconnect={() => { confirming = false; close(); onBack(); }} />
{/if}

{#if waking}
  <WakeFlow {host} mode="connect" ask={false} onDone={(r) => { waking = false; if (r === 'up' || r === 'anyway') connect(null); }} />
{/if}

{#if powerOpen && host}
  <!-- The session closes before the machine is asked (it would only drop). -->
  <PowerDialog {host} onClose={() => (powerOpen = false)}
    onBeforeRun={() => { if (stage === 'screen' || stage === 'connecting') { close(); stage = 'ended'; error = ''; } }}
    onDone={(_, text) => { powerOpen = false; close(); toast(text); onBack(); }} />
{/if}

<style>
  /* The host on its way, or why it isn't: centered in the page's width. */
  .host-load { max-width: 520px; padding-block: 40px; }
  .head { display: flex; align-items: baseline; gap: 14px; flex-wrap: wrap; margin-bottom: var(--s4); }
  h1 { margin: 0; font-size: var(--fs-title); }
  .link { background: none; border: 0; color: var(--accent); font: inherit; cursor: pointer; padding: 0; }
  .card { display: flex; flex-direction: column; gap: 14px; max-width: 520px; padding: var(--s5); border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: var(--fs-meta); font-weight: 600; }
  .field .hint { font-size: var(--fs-meta); font-weight: 400; color: var(--text-3); }
  .row { display: flex; gap: var(--s2); flex-wrap: wrap; }
  .check { display: flex; gap: var(--s2); align-items: flex-start; font-size: var(--fs-body); }
  .small { font-size: var(--fs-meta); }
  .button.small { height: 32px; padding: 0 var(--s3); font-size: var(--fs-meta); white-space: nowrap; }
  .info { display: grid; grid-template-columns: auto 1fr; gap: var(--s2) var(--s4); margin: 0 0 var(--s4); }
  .info dt { color: var(--text-3); }
  .info dd { margin: 0; overflow-wrap: anywhere; }

  /* The viewer fills the window, dark whatever the theme, as the app's session
     screen and the agent's browser viewer do. */
  .viewer { display: none; position: fixed; inset: 0; z-index: 40; flex-direction: column; background: var(--surround); color: var(--text); }
  .viewer.on { display: flex; }
  .holder { position: relative; flex: 1; min-height: 0; overflow: hidden; touch-action: none; -webkit-user-select: none; user-select: none; -webkit-touch-callout: none; }
  .holder > canvas { position: absolute; outline: none; touch-action: none; }
  .kb-capture { position: absolute; top: 0; left: 0; width: 1px; height: 1px; padding: 0; border: 0; margin: 0; opacity: 0; resize: none; overflow: hidden;
    color: transparent; background: transparent; caret-color: transparent; pointer-events: none; font-size: var(--fs-name); z-index: -1; }
  .cursor { position: absolute; pointer-events: none; z-index: 1; image-rendering: pixelated; }
  .loupe { position: absolute; width: 124px; height: 124px; border-radius: 50%; overflow: hidden; pointer-events: none; z-index: 1;
    background: var(--surround); box-shadow: 0 0 0 2.5px var(--accent), var(--shadow-lg); }
  .loupe canvas { display: block; width: 100%; height: 100%; }
  canvas.hidden { display: none; }
  /* The picture as it was while it reconnects: still, grayed, softened. */
  /* Reconnecting: the picture grays and blurs as the card fades in, as the
     app's retry view; at once with less motion. */
  canvas.stale { filter: grayscale(1) brightness(0.5) blur(4px); transition: filter var(--move) var(--ease); }
  @media (prefers-reduced-motion: reduce) { canvas.stale { transition: none; } }
  /* Only watching: a plain arrow, as in the app and the browser viewer. */
  canvas.view-only { cursor: default !important; }
  /* Recording: a badge in the corner below the toolbar, as the app's. */
  .rec { position: absolute; top: 68px; left: 12px; z-index: 2; padding: var(--s1) 10px; border-radius: 999px; background: color-mix(in srgb, var(--raised) 94%, transparent); border: 1px solid color-mix(in srgb, var(--danger) 40%, transparent); color: var(--danger); font: 600 13px var(--font); font-variant-numeric: tabular-nums; }
  .rec { display: inline-flex; align-items: center; gap: 6px; }
  .rec i { width: 8px; height: 8px; border-radius: 50%; background: var(--danger); }
  /* The toolbar put away: the viewer's tab, a band at the top edge sunk so
     only a sliver shows, dropping a little under the pointer, in a quiet
     neutral color (no quality report here; the app's and the viewer's are
     neutral too). A thumb's height to hit. */
  .tab { position: absolute; top: 0; left: 50%; transform: translateX(-50%); width: 100px; height: 24px; padding: 0; border: 0;
    background: transparent; cursor: pointer; z-index: 2; overflow: hidden; }
  @media (pointer: coarse) { .tab { width: 112px; height: 44px; } }
  .tab::before { content: ''; position: absolute; top: 0; left: calc(50% - 38px); width: 76px; height: 24px; border-radius: 0 0 var(--r-md) var(--r-md);
    background: color-mix(in srgb, var(--text) 55%, transparent); box-shadow: var(--shadow-sm); transform: translateY(-15px);
    transition: transform var(--quick) cubic-bezier(.2, .7, .2, 1); }
  .tab:hover::before, .tab:focus-visible::before { transform: translateY(-5px); }
  @media (prefers-reduced-motion: reduce) { .tab::before { transition: none; } }
  /* Frosted, as the app's, with 12 px corners and full-strength icons;
     compact with a mouse (it covers less of the picture), a finger's size on
     a touch screen. 8 px from the top, as the app's and the viewer's. */
  .bar { position: absolute; top: 8px; left: 50%; transform: translateX(-50%); display: flex; align-items: center; gap: 2px; padding: var(--s1);
    border-radius: var(--r-md); background: color-mix(in srgb, var(--raised) 82%, transparent); border: 1px solid color-mix(in srgb, var(--border-strong) 70%, transparent);
    -webkit-backdrop-filter: blur(14px); backdrop-filter: blur(14px); box-shadow: var(--shadow-md); z-index: 2; max-width: calc(100vw - 16px); box-sizing: border-box; }
  .icon { display: inline-flex; align-items: center; justify-content: center; width: 40px; height: 40px; padding: 0; border: 0; border-radius: var(--r-md);
    background: transparent; color: var(--text); cursor: pointer; }
  .bar .icon { width: 36px; height: 36px; }
  .bar .icon :global(svg) { width: 20px; height: 20px; }
  .bar.touch .icon { width: var(--min-tap); height: var(--min-tap); }
  .bar.touch .icon :global(svg) { width: 22px; height: 22px; }
  .icon:hover, .icon[aria-expanded='true'] { background: var(--high); }
  /* On (the special keys shown, only watching), as the app's selected buttons. */
  .icon[aria-pressed='true'] { color: var(--accent); }
  .icon { flex: none; }
  /* The computer's name first, as on the app's toolbar: a dot that's green
     once the picture is here, then a line before the buttons. */
  .bar .host { display: inline-flex; align-items: center; gap: var(--s2); min-width: 0; padding: 0 var(--s2) 0 10px; }
  /* Before the first picture: a faint neutral grey, as on every side. */
  .bar .host i { flex: none; width: 8px; height: 8px; border-radius: 50%; background: var(--text-3); }
  .bar .host i.live { background: var(--online); }
  .bar .host span { min-width: 0; max-width: 180px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 14px; font-weight: 600; }
  .bar.touch .host span { font-size: var(--fs-body); }
  .bar .divider { flex: none; width: 1px; height: 22px; margin-right: 2px; background: var(--border-strong); }
  @media (max-width: 519px) { .bar .host span { max-width: 120px; } }
  .icon:focus-visible, .item:focus-visible, .tab:focus-visible, .keybar button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  /* More: under its button, its right edge on the bar's (top and right set
     as it opens); 20 px icons, 15 px words, 44 px rows. */
  .menu { position: absolute; top: 60px; right: 8px; min-width: 250px; max-width: calc(100vw - 16px); padding: 6px 0; border-radius: var(--r-md);
    background: var(--raised); border: 1px solid var(--border-strong); box-shadow: var(--shadow-md); z-index: 3; max-height: calc(100dvh - 90px); max-height: min(calc(100dvh - 90px), calc(100% - 76px)); overflow-y: auto; overscroll-behavior: contain; touch-action: pan-y; -webkit-overflow-scrolling: touch;
    padding-bottom: calc(6px + env(safe-area-inset-bottom));
    scrollbar-width: thin; scrollbar-color: var(--border-strong) transparent;
    /* A soft edge shows when there is more above or below to scroll to. */
    background:
      linear-gradient(var(--raised) 30%, color-mix(in srgb, var(--raised) 0%, transparent)) top / 100% 28px no-repeat local,
      linear-gradient(color-mix(in srgb, var(--raised) 0%, transparent), var(--raised) 70%) bottom / 100% 28px no-repeat local,
      radial-gradient(farthest-side at 50% 0, rgba(0, 0, 0, 0.5), rgba(0, 0, 0, 0)) top / 100% 12px no-repeat scroll,
      radial-gradient(farthest-side at 50% 100%, rgba(0, 0, 0, 0.5), rgba(0, 0, 0, 0)) bottom / 100% 12px no-repeat scroll,
      var(--raised); }
  .item { display: flex; align-items: center; justify-content: flex-start; gap: 14px; width: 100%; min-height: 44px; padding: 0 var(--s4); border: 0; background: transparent; color: var(--text);
    font: inherit; font-size: var(--fs-body); text-align: left; cursor: pointer; }
  .item :global(svg) { flex: none; }
  /* Not centered by the touch rule for icon buttons (app.css): a row's icon
     and words start at its left. */
  .menu .item { justify-content: flex-start; }
  /* On a phone, a sheet up from the bottom of the picture: the special keys
     stay below it, a scrim over the rest. */
  .menu.sheet { top: auto !important; right: 0 !important; left: 0; bottom: var(--kb, 0px); min-width: 0; max-width: none; max-height: min(80%, calc(100% - var(--kb, 0px) - 72px));
    border-radius: var(--r-lg) var(--r-lg) 0 0; border-bottom: 0; padding-top: 22px; box-shadow: var(--shadow-lg); animation: sheet-up var(--move) var(--ease); }
  .menu.sheet::before { content: ''; position: absolute; top: 8px; left: calc(50% - 18px); width: 36px; height: 4px; border-radius: 2px; background: var(--border-strong); }
  .scrim { position: absolute; inset: 0; z-index: 3; background: rgb(0 0 0 / 0.5); animation: scrim-in var(--move) var(--ease); }
  @keyframes sheet-up { from { transform: translateY(100%); } }
  @keyframes scrim-in { from { opacity: 0; } }
  @media (prefers-reduced-motion: reduce) { .menu.sheet, .scrim { animation: none; } }
  :global([data-calm]) .menu.sheet, :global([data-calm]) .scrim { animation: none; }
  .item:hover:not(:disabled) { background: var(--high); }
  .item:disabled { opacity: 0.4; cursor: default; }
  .menu hr { margin: 6px 0; border: 0; border-top: 1px solid var(--border); }
  /* Performance: frosted, so it reads over a white window as well as a
     dark one, below the toolbar at the left, as the app's. */
  .perf { position: absolute; left: 12px; top: 68px; z-index: 2; display: flex; flex-direction: column; gap: var(--s2); padding: var(--s2) var(--s3); border-radius: var(--r-md);
    background: color-mix(in srgb, var(--raised) 90%, transparent); border: 1px solid var(--border); -webkit-backdrop-filter: blur(14px); backdrop-filter: blur(14px); pointer-events: none; }
  /* The minimap: below the toolbar at the right, as the app's; what's off
     screen dimmed, what's on it outlined. */
  .minimap { position: absolute; right: 12px; top: 68px; z-index: 2; border-radius: var(--r-sm); overflow: hidden; border: 1px solid rgb(255 255 255 / 0.3);
    box-shadow: var(--shadow-md); background: #000; opacity: 0; pointer-events: none; transition: opacity var(--move) var(--ease); touch-action: none; cursor: grab; }
  .minimap.on { opacity: 1; pointer-events: auto; }
  .minimap canvas { display: block; width: 100%; height: 100%; }
  .minimap .seen { position: absolute; box-sizing: border-box; border: 1.5px solid var(--accent); border-radius: 3px; box-shadow: 0 0 0 9999px rgb(0 0 0 / 0.45); }
  @media (prefers-reduced-motion: reduce) { .minimap { transition: none; } }
  .perf.below-rec { top: 104px; }
  .perf-row { display: flex; align-items: flex-end; gap: var(--s3); }
  .perf .cell { display: flex; flex-direction: column; gap: 1px; }
  .perf .k { font: 600 12px var(--font); color: var(--text-2); }
  .perf .v { display: inline-flex; align-items: center; gap: var(--s1); font: 600 12px var(--font); font-variant-numeric: tabular-nums; color: var(--text); }
  .perf .dot { width: 6px; height: 6px; border-radius: 50%; background: var(--text-3); }
  .perf .dot.good { background: var(--online); }
  .perf .dot.fair { background: var(--accent); }
  .perf .dot.poor { background: var(--danger); }
  /* What the session says: a pill at the top center below the toolbar, as
     the app's and the viewer's. */
  .notice { position: absolute; top: 68px; left: 50%; transform: translateX(-50%); max-width: min(440px, calc(100vw - 32px)); box-sizing: border-box; padding: var(--s2) 14px; border-radius: var(--r-md);
    background: color-mix(in srgb, var(--raised) 94%, transparent); border: 1px solid var(--border-strong); box-shadow: var(--shadow-md); pointer-events: none; z-index: 2; font-size: var(--fs-body); text-align: center;
 }
  .keybar { display: flex; gap: 6px; padding: 6px var(--s2) calc(6px + env(safe-area-inset-bottom)); overflow-x: auto; background: color-mix(in srgb, var(--raised) 94%, transparent);
    border-top: 1px solid var(--border); flex: none; -webkit-overflow-scrolling: touch; }
  .keybar button { flex: none; min-width: 44px; height: 38px; padding: 0 10px; border: 1px solid var(--border-strong); border-radius: var(--r-sm); background: var(--raised); color: var(--text);
    font: 600 13px system-ui, sans-serif; touch-action: manipulation; cursor: pointer; }
  .keybar button.on { background: var(--accent-muted); border-color: var(--accent); color: var(--accent); }
  .keybar .sep { flex: none; width: 1px; background: var(--border-strong); margin: var(--s1) 2px; }
  .keybar button.kb { display: inline-flex; align-items: center; justify-content: center; }
  .files { position: absolute; top: 68px; right: 12px; width: min(380px, calc(100vw - 24px)); max-height: calc(100vh - 100px); overflow: auto; z-index: 2;
    display: flex; flex-direction: column; gap: 10px; padding: 14px var(--s4); border: 1px solid var(--border-strong); border-radius: var(--r-md); background: var(--raised); color: var(--text);
    box-shadow: var(--shadow-md); }
  .files-top { display: flex; align-items: flex-start; gap: var(--s2); }
  .files-head { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: 2px; }
  .files .send { align-self: flex-start; display: inline-flex; align-items: center; gap: var(--s2); }
  .files .sends { display: flex; flex-direction: column; gap: var(--s1); }
  .files ul { margin: 0; padding: 0; list-style: none; max-height: 240px; overflow: auto; border: 1px solid var(--border-strong); border-radius: var(--r-md); }
  .files li { display: flex; gap: var(--s3); align-items: center; min-height: 52px; padding: 4px var(--s1) 4px var(--s3); border-bottom: 1px solid var(--border); color: var(--text-2); }
  .files li:last-child { border-bottom: 0; }
  .files li.empty { justify-content: center; padding: var(--s4); }
  .files .shared-name { flex: 1; min-width: 0; display: flex; flex-direction: column; }
  .files .shared-title { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; color: var(--text); }
  .files .icon { flex: none; display: inline-flex; align-items: center; justify-content: center; width: 36px; height: 36px; padding: 0; border: 0; border-radius: var(--r-sm); background: none; color: var(--text-2); cursor: pointer; }
  .files .icon:hover { background: var(--high); color: var(--text); }
  @media (pointer: coarse) { .files .icon { width: var(--min-tap); height: var(--min-tap); } }
  .files :global(.muted) { color: var(--text-2); }
  .rest { display: flex; align-items: center; gap: var(--s2); margin-top: var(--s3); font-size: var(--fs-body); cursor: pointer; }
</style>
