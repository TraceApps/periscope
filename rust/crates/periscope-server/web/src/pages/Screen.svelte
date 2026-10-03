<!-- A remote desktop (VNC or RDP) to a saved host, in a canvas: the server runs
     the connection and sends the pictures; the pointer and keys go back. Asks
     how to sign in each time (nothing is kept), and about a certificate the
     first time. -->
<script>
  import { api } from '../lib/api.js';
  import PasswordInput from '../lib/PasswordInput.svelte';
  import { scancode, keysym } from '../lib/keys.js';
  import Icon from '../lib/Icon.svelte';
  import Modal from '../lib/Modal.svelte';
  import DisplayOptions from '../lib/DisplayOptions.svelte';
  import WakeFlow from '../lib/WakeFlow.svelte';

  let { id, onBack } = $props();
  let host = $state(null);
  // Waking the host after it didn't answer, as the app's Wake and Connect.
  let waking = $state(false);
  let stage = $state('form');
  let username = $state('');
  let password = $state('');
  let domain = $state('');
  let useDrive = $state(true);
  let auth = $state('auto');
  let options = $state({});
  let gatewayPassword = $state('');
  // What signed in, in this tab's memory only, to sign in again if the connection drops.
  let creds = null;
  let leaving = false;
  let attempts = 0;
  let reconnecting = $state(false);
  let retryTimer = null;
  // Recording and picture-in-picture, from the canvas.
  let recorder = null, recDest = null, recTick = null, recStart = 0, pipVideo = null;
  let recording = $state(false);
  let recElapsed = $state('0:00');
  let error = $state('');
  let ask = $state(null);
  let size = $state({ width: 0, height: 0 });
  let clipboardText = $state('');
  let canvas = $state(null);
  let holder = $state(null);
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
  let isFull = $state(false);
  let viewOnly = $state(false);
  let keysOpen = $state(false);
  let notice = $state('');
  let info = $state(false);
  let mods = $state({ ctrl: false, alt: false, shift: false, meta: false });
  const coarse = typeof matchMedia === 'function' && matchMedia('(pointer: coarse)').matches;
  let touchMode = $state(coarse ? 'trackpad' : 'direct');
  let stats = $state({ fps: 0, kbps: 0 });
  let frames = 0, received = 0, statTimer = null, barTimer = null, noticeTimer = null;

  $effect(() => {
    api('GET', `/hosts/${id}`).then((r) => {
      host = r;
      if (host) {
        username = host.username;
        auth = host.auth || 'auto';
        options = { ...(host.options ?? {}) };
        useDrive = options.drive !== false;
        document.title = `${host.label} · Remote Desktop`;
      } else error = "That host isn't there.";
    }).catch((e) => (error = e.message));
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
      micError = e?.name === 'NotAllowedError' ? 'The browser blocked the microphone, so the computer hears nothing.' : 'No microphone could be opened.';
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
    reconnecting = false;
    stopRecording();
    try { pipVideo?.srcObject && document.pictureInPictureElement === pipVideo && document.exitPictureInPicture(); } catch {}
    clearInterval(statTimer);
    clearTimeout(barTimer);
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
  }

  const send = (m) => socket?.readyState === 1 && socket.send(JSON.stringify(m));

  function connect(trust, retry = false) {
    error = '';
    ask = null;
    leaving = false;
    if (!retry) {
      attempts = 0;
      creds = { username, password, domain, auth, options: { ...options }, gatewayPassword, useDrive };
      viewOnly = options.view_only === true;
      muted = options.sound === false;
      micMuted = false;
      stage = 'connecting';
    }
    const c = creds ?? { username, password, domain, auth, options, gatewayPassword, useDrive };
    // Made in the click that asked to connect, which is what lets it play.
    if (host?.protocol === 'rdp' && !audio) {
      try { audio = new (window.AudioContext || window.webkitAudioContext)(); playAt = 0; } catch { audio = null; }
    }
    const proto = location.protocol === 'https:' ? 'wss' : 'ws';
    socket = new WebSocket(`${proto}://${location.host}/api/hosts/${id}/screen`);
    socket.binaryType = 'arraybuffer';
    queue = Promise.resolve();
    socket.onopen = () => {
      const box = holder?.getBoundingClientRect();
      socket.send(JSON.stringify({
        username: c.username, password: c.password, domain: c.domain, auth: c.auth, options: c.options, gateway_password: c.gatewayPassword,
        trust: trust ?? null, drive: host?.protocol === 'rdp' && c.useDrive, microphone: host?.protocol === 'rdp' && c.options?.microphone === true,
        width: Math.round(box?.width || 1280), height: Math.round(box?.height || 720),
      }));
    };
    socket.onmessage = (e) => {
      if (typeof e.data === 'string') {
        const m = JSON.parse(e.data);
        if (m.type === 'ready') {
          if (reconnecting) { reconnecting = false; attempts = 0; say('Reconnected.'); }
          if (stage !== 'screen') {
            stage = 'screen';
            password = '';
            barOpen = true;
            // The toolbar folds into its tab a few seconds after connecting.
            barTimer = setTimeout(() => { if (!menuOpen) barOpen = false; }, 4000);
            frames = 0; received = 0;
            statTimer = setInterval(() => { stats = { fps: frames, kbps: Math.round((received * 8) / 1000) }; frames = 0; received = 0; }, 1000);
            queueMicrotask(() => { canvas?.focus(); watchSize(); });
          }
          resizeTo(m.width, m.height);
        } else if (m.type === 'size') resizeTo(m.width, m.height);
        else if (m.type === 'clipboard') clipboardText = m.text;
        else if (m.type === 'drive') { drive = m.token; loadFiles(); }
        else if (m.type === 'mic') { if (m.rate > 0) micStart(m.rate); else micStop(false); }
        else if (m.type === 'hostkey') { ask = m; stage = 'form'; }
        else if (m.type === 'error') { micStop(true); error = m.error; reconnecting = false; creds = null; stage = stage === 'screen' ? 'ended' : 'form'; }
        else if (m.type === 'closed') { micStop(true); stage = 'ended'; }
      } else {
        const data = e.data;
        received += data.byteLength;
        queue = queue.then(() => draw(data)).catch(() => {});
      }
    };
    const mine = socket;
    socket.onclose = () => {
      if (mine !== socket || leaving) return;
      if (stage === 'screen') reconnect();
      else if (stage === 'connecting') { stage = 'form'; error ||= 'The connection closed.'; }
    };
  }

  // The connection dropped while it was in use: sign in again, a few times,
  // with what was typed, which is only in this tab's memory.
  function reconnect() {
    if (!creds || attempts >= 3) { reconnecting = false; creds = null; stage = 'ended'; error ||= 'The connection was lost.'; return; }
    attempts++;
    reconnecting = true;
    // The old session's microphone stops with it; the new one asks for it again.
    micStop(false);
    clearInterval(driveTimer);
    drive = null; filesOpen = false;
    retryTimer = setTimeout(() => connect(null, true), 1500 * attempts);
  }

  function resizeTo(width, height) {
    size = { width, height };
    if (canvas) { canvas.width = width; canvas.height = height; ctx = canvas.getContext('2d'); }
  }

  // The desktop follows the window, after it stops changing.
  function watchSize() {
    if (!holder || observer) return;
    observer = new ResizeObserver(() => {
      clearTimeout(resizeTimer);
      resizeTimer = setTimeout(() => {
        const b = holder.getBoundingClientRect();
        send({ t: 'r', w: Math.round(b.width), h: Math.round(b.height) });
      }, 500);
    });
    observer.observe(holder);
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
  function toggleFiles() {
    filesOpen = !filesOpen;
    clearInterval(driveTimer);
    if (filesOpen) { loadFiles(); driveTimer = setInterval(loadFiles, 3000); }
  }
  function sendFile(list) {
    const file = list?.[0];
    if (!file || !drive) return;
    sending = { name: file.name, done: 0, total: file.size };
    const xhr = new XMLHttpRequest();
    xhr.open('PUT', `/api/screen-drive/${drive}/file?name=${encodeURIComponent(file.name)}`);
    xhr.upload.onprogress = (e) => { sending = { ...sending, done: e.loaded }; };
    xhr.onload = () => {
      sending = null;
      if (xhr.status !== 200) { try { driveError = JSON.parse(xhr.responseText).error; } catch { driveError = 'The upload failed.'; } }
      loadFiles();
    };
    xhr.onerror = () => { sending = null; driveError = 'The upload broke off.'; };
    xhr.send(file);
  }
  async function removeFile(name) {
    try { await api('DELETE', `/screen-drive/${drive}/file?name=${encodeURIComponent(name)}`); } catch (e) { driveError = e.message; }
    loadFiles();
  }
  const bytes = (n) => (n < 1e3 ? `${n} B` : n < 1e6 ? `${Math.round(n / 1e3)} KB` : n < 1e9 ? `${(n / 1e6).toFixed(1)} MB` : `${(n / 1e9).toFixed(2)} GB`);

  async function draw(buffer) {
    const v = new DataView(buffer);
    const kind = v.getUint8(0);
    if (kind === 4) { play(buffer); return; }
    if (kind === 3) {
      const [w, h, hx, hy] = [1, 3, 5, 7].map((o) => v.getUint16(o, true));
      if (!w || !h) { if (canvas) canvas.style.cursor = 'default'; return; }
      const px = await inflate(new Uint8Array(buffer, 9));
      const tmp = document.createElement('canvas');
      tmp.width = w; tmp.height = h;
      tmp.getContext('2d').putImageData(new ImageData(new Uint8ClampedArray(px), w, h), 0, 0);
      if (canvas) canvas.style.cursor = `url(${tmp.toDataURL()}) ${hx} ${hy}, default`;
      return;
    }
    const [x, y, w, h] = [1, 3, 5, 7].map((o) => v.getUint16(o, true));
    if (!ctx) return;
    if (kind === 1 || kind === 2) frames++;
    if (kind === 1) {
      const px = await inflate(new Uint8Array(buffer, 9));
      ctx.putImageData(new ImageData(new Uint8ClampedArray(px), w, h), x, y);
    } else if (kind === 2) {
      const bitmap = await createImageBitmap(new Blob([new Uint8Array(buffer, 9)], { type: 'image/jpeg' }));
      ctx.drawImage(bitmap, x, y);
      bitmap.close();
    }
  }

  // Where the pointer is on the desktop, in its own pixels.
  function at(e) {
    const r = canvas.getBoundingClientRect();
    return {
      x: Math.max(0, Math.min(size.width - 1, Math.round(((e.clientX - r.left) / r.width) * size.width))),
      y: Math.max(0, Math.min(size.height - 1, Math.round(((e.clientY - r.top) / r.height) * size.height))),
    };
  }
  // Trackpad touch: a finger moves the pointer by how far it travels, a tap
  // clicks, two fingers tap for a right click and drag to scroll.
  const fingers = new Map();
  let virtual = { x: 0, y: 0 };
  let tap = null;
  let scrolled = 0;
  const trackpad = (e) => e.pointerType === 'touch' && touchMode === 'trackpad';
  function pointer(e) {
    if (viewOnly) return;
    if (trackpad(e)) return touchPad(e);
    buttons = e.buttons;
    send({ t: 'p', ...at(e), b: e.buttons });
  }
  function touchPad(e) {
    const r = canvas.getBoundingClientRect();
    const k = size.width / r.width;
    if (e.type === 'pointerdown') {
      fingers.set(e.pointerId, { x: e.clientX, y: e.clientY });
      if (fingers.size === 1) { tap = { at: Date.now(), moved: 0, two: false }; }
      else if (tap) tap.two = true;
      if (!virtual.x && !virtual.y) virtual = { x: size.width / 2, y: size.height / 2 };
    } else if (e.type === 'pointermove' && fingers.has(e.pointerId)) {
      const f = fingers.get(e.pointerId);
      const dx = e.clientX - f.x, dy = e.clientY - f.y;
      fingers.set(e.pointerId, { x: e.clientX, y: e.clientY });
      if (tap) tap.moved += Math.abs(dx) + Math.abs(dy);
      if (fingers.size === 1) {
        virtual = { x: Math.max(0, Math.min(size.width - 1, virtual.x + dx * k * 1.6)), y: Math.max(0, Math.min(size.height - 1, virtual.y + dy * k * 1.6)) };
        send({ t: 'p', x: Math.round(virtual.x), y: Math.round(virtual.y), b: buttons });
      } else if (fingers.size === 2) {
        scrolled += dy;
        if (Math.abs(scrolled) > 24) { send({ t: 'w', x: Math.round(virtual.x), y: Math.round(virtual.y), dx: 0, dy: scrolled > 0 ? -1 : 1 }); scrolled = 0; }
      }
    } else if (e.type === 'pointerup' || e.type === 'pointercancel') {
      if (tap && Date.now() - tap.at < 300 && tap.moved < 14) {
        const b = tap.two ? 2 : 1, x = Math.round(virtual.x), y = Math.round(virtual.y);
        send({ t: 'p', x, y, b }); send({ t: 'p', x, y, b: 0 });
      }
      fingers.delete(e.pointerId);
      if (!fingers.size) tap = null;
    }
  }
  function wheel(e) {
    e.preventDefault();
    if (viewOnly) return;
    send({ t: 'w', ...at(e), dx: Math.sign(e.deltaX), dy: Math.sign(e.deltaY) });
  }
  function key(e, down) {
    // The page's own shortcuts stay with the page only when it isn't focused.
    e.preventDefault();
    if (viewOnly) return;
    send({ t: 'k', sym: keysym(e), code: scancode(e), down });
  }
  function paste(e) {
    const t = e.clipboardData?.getData('text');
    if (t && !viewOnly) { e.preventDefault(); send({ t: 'c', text: t }); }
  }
  function say(text) {
    notice = text;
    clearTimeout(noticeTimer);
    noticeTimer = setTimeout(() => (notice = ''), 3500);
  }
  // The keys a phone's keyboard hasn't got, sent as a real keyboard would.
  const MODS = { ctrl: ['Control', 'ControlLeft'], alt: ['Alt', 'AltLeft'], shift: ['Shift', 'ShiftLeft'], meta: ['Meta', 'MetaLeft'] };
  const fake = (key, code) => ({ key, code, location: /Left$/.test(code) ? 1 : 0 });
  function press(key, code) {
    if (viewOnly) return;
    const on = Object.keys(MODS).filter((m) => mods[m]);
    const go = (k, c, down) => { const ev = fake(k, c); send({ t: 'k', sym: keysym(ev), code: scancode(ev), down }); };
    for (const m of on) go(...MODS[m], true);
    go(key, code, true); go(key, code, false);
    for (const m of on.reverse()) go(...MODS[m], false);
    mods = { ctrl: false, alt: false, shift: false, meta: false };
    canvas?.focus();
  }
  const KEYS = [
    ['Esc', 'Escape', 'Escape'], ['Tab', 'Tab', 'Tab'], ['Home', 'Home', 'Home'], ['End', 'End', 'End'], ['PgUp', 'PageUp', 'PageUp'], ['PgDn', 'PageDown', 'PageDown'],
    ['←', 'ArrowLeft', 'ArrowLeft'], ['↑', 'ArrowUp', 'ArrowUp'], ['↓', 'ArrowDown', 'ArrowDown'], ['→', 'ArrowRight', 'ArrowRight'], ['Del', 'Delete', 'Delete'], ['Ins', 'Insert', 'Insert'],
    ...Array.from({ length: 12 }, (_, i) => [`F${i + 1}`, `F${i + 1}`, `F${i + 1}`]),
  ];
  async function fullscreen() {
    try {
      if (document.fullscreenElement) await document.exitFullscreen();
      else {
        await viewerEl.requestFullscreen();
        // Alt+Tab, the Windows key and Ctrl+W go to the computer, not the browser.
        try { await navigator.keyboard?.lock?.(); } catch {}
      }
    } catch (e) { say(`Full screen didn't start (${e?.message || e}).`); }
  }
  function screenshot() {
    canvas?.toBlob((b) => {
      if (!b) return;
      const a = document.createElement('a');
      a.href = URL.createObjectURL(b);
      a.download = `${host?.label ?? 'desktop'} ${new Date().toISOString().slice(0, 19).replace(/[:T]/g, '-')}.png`;
      a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 4000);
      say('Screenshot saved.');
    });
  }
  async function sendMyClipboard() {
    try {
      const t = await navigator.clipboard.readText();
      if (t) { send({ t: 'c', text: t }); say('Clipboard sent. Paste on the computer with Ctrl+V.'); }
      else say('Your clipboard has no text.');
    } catch { say("The browser didn't allow reading your clipboard."); }
  }
  async function copyRemote() {
    try { await navigator.clipboard.writeText(clipboardText); say('Copied.'); } catch { say("The browser didn't allow that."); }
  }
  function startRecording() {
    if (!canvas || typeof MediaRecorder === 'undefined') { say("This browser can't record."); return; }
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
      say('Recording. Stop it from the menu; the file is saved here.');
    } catch (e) { say(`Recording didn't start (${e?.message || e}).`); }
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
    } catch (e) { say(`Picture-in-picture didn't start (${e?.message || e}).`); }
  }
  function disconnect() { close(); creds = null; stage = 'ended'; }
  $effect(() => {
    const changed = () => { isFull = !!document.fullscreenElement; if (!isFull) { try { navigator.keyboard?.unlock?.(); } catch {} } };
    document.addEventListener('fullscreenchange', changed);
    return () => document.removeEventListener('fullscreenchange', changed);
  });
  function ctrlAltDel() {
    for (const [code, sym] of [[0x1d, 0xffe3], [0x38, 0xffe9], [0xe053, 0xffff]]) send({ t: 'k', sym, code, down: true });
    for (const [code, sym] of [[0xe053, 0xffff], [0x38, 0xffe9], [0x1d, 0xffe3]]) send({ t: 'k', sym, code, down: false });
  }
</script>

{#if stage !== 'screen' && stage !== 'connecting'}
  <header class="head">
    <button class="link" type="button" onclick={() => { close(); onBack(); }}>&larr; Computers</button>
    <h1>{host?.label ?? 'Remote Desktop'}</h1>
    {#if host}<span class="muted">{host.protocol.toUpperCase()} · {host.username ? `${host.username}@` : ''}{host.address}{host.port !== (host.protocol === 'rdp' ? 3389 : 5900) ? `:${host.port}` : ''}</span>{/if}
  </header>
{/if}

{#if stage === 'form' && host}
  <form class="card" onsubmit={(e) => { e.preventDefault(); connect(null); }}>
    {#if ask}
      <div class="warn" role="alert">
        <b>{host.trusted ? "This host's certificate has changed." : 'A new certificate.'}</b>
        <span>{host.trusted ? 'It could be a reinstall, or someone in the way. Only trust it if you know why.' : 'This is the first time here. Check the fingerprint if you can.'}</span>
        <code>{ask.fingerprint}</code>
        <div class="row">
          <button class="button" type="button" onclick={() => (ask = null)}>Don't Trust</button>
          <button class="button primary" type="button" onclick={() => connect(ask.fingerprint)}>Trust and Connect</button>
        </div>
      </div>
    {/if}
    <div class="field"><label for="s-user">User{host.protocol === 'vnc' ? ' (If It Asks)' : ''}</label><input id="s-user" bind:value={username} autocapitalize="off" autocomplete="off"></div>
    <div class="field"><label for="s-pass">Password</label><PasswordInput id="s-pass" bind:value={password} autocomplete="off" /></div>
    {#if host.protocol === 'rdp'}
      <div class="field"><label for="s-domain">Domain (Optional)</label><input id="s-domain" bind:value={domain} autocapitalize="off" autocomplete="off"></div>
      <div class="field"><label for="s-auth">Authentication</label>
        <select id="s-auth" bind:value={auth}>
          <option value="auto">Automatic</option>
          <option value="tls">TLS only (KDE and many Linux hosts)</option>
          <option value="nla">NLA / CredSSP (most Windows hosts)</option>
        </select>
        <span class="hint">Automatic tries the strongest first. If the host says it can't find the user, or refuses, try TLS only. Save it on the host under Edit.</span></div>
    {/if}
    {#if host.protocol === 'rdp' && options.gateway}
      <div class="field"><label for="s-gwpass">Gateway Password</label><PasswordInput id="s-gwpass" bind:value={gatewayPassword} autocomplete="off" /></div>
    {/if}
    <DisplayOptions bind:value={options} rdp={host.protocol === 'rdp'} />
    {#if host.protocol === 'rdp'}
      <label class="check"><input type="checkbox" bind:checked={useDrive}> Shared Files <span class="muted small">(a drive named Periscope on the computer)</span></label>
    {/if}
    <span class="muted small">Nothing you type here is kept. It goes to the server only to sign in, and stays in this tab only to sign in again if the connection drops.</span>
    {#if error}<p class="error" role="alert">{error}</p>{/if}
    <div class="row"><button class="button primary">Connect</button>{#if error && host?.mine && host.options?.mac}<button class="button" type="button" onclick={() => (waking = true)}><Icon name="bolt" size={16} />Wake and Connect</button>{/if}</div>
  </form>
{:else if stage === 'ended'}
  <p>The session ended.{error ? ` ${error}` : ''}</p>
  <div class="row"><button class="button primary" type="button" onclick={() => { close(); error = ''; stage = 'form'; }}>Reconnect</button>{#if error && host?.mine && host.options?.mac}<button class="button" type="button" onclick={() => { close(); stage = 'form'; waking = true; }}><Icon name="bolt" size={16} />Wake and Connect</button>{/if}</div>
{/if}

<div class="viewer" class:on={stage === 'screen' || stage === 'connecting'} bind:this={viewerEl} role="presentation">
  <div class="holder" bind:this={holder}>
    <canvas
      bind:this={canvas}
      tabindex="0"
      aria-label="Remote desktop"
      class:hidden={stage !== 'screen'}
      class:view-only={viewOnly}
      onpointermove={pointer}
      onpointerdown={(e) => { canvas.focus(); canvas.setPointerCapture(e.pointerId); menuOpen = false; pointer(e); }}
      onpointerup={pointer}
      onpointercancel={pointer}
      onwheel={wheel}
      oncontextmenu={(e) => e.preventDefault()}
      onkeydown={(e) => key(e, true)}
      onkeyup={(e) => key(e, false)}
      onpaste={paste}
    ></canvas>
  </div>
  {#if stage === 'connecting'}
    <div class="connecting" role="status">
      <span class="spinner" aria-hidden="true"></span>
      <span>Connecting to {host?.label ?? 'the computer'}…</span>
      <button class="button small text" type="button" onclick={() => { close(); stage = 'form'; }}>Cancel</button>
    </div>
  {/if}
  {#if stage === 'screen'}
    <button class="tab" type="button" aria-label={barOpen ? 'Hide the toolbar' : 'Show the toolbar'} aria-expanded={barOpen}
      onclick={() => { barOpen = !barOpen; menuOpen = false; clearTimeout(barTimer); }}></button>
    {#if barOpen}
      <div class="bar" role="toolbar" aria-label="Remote desktop">
        <button class="icon" type="button" title="Back to Computers" aria-label="Back to Computers" onclick={() => { close(); onBack(); }}><Icon name="back" size={22} /></button>
        {#if coarse}
          <button class="icon" type="button" title={touchMode === 'trackpad' ? 'Trackpad Touch (Tap for Direct)' : 'Direct Touch (Tap for Trackpad)'}
            aria-label="Touch Mode" onclick={() => { touchMode = touchMode === 'trackpad' ? 'direct' : 'trackpad'; say(touchMode === 'trackpad' ? 'Trackpad: drag to move, tap to click, two fingers to right-click or scroll.' : 'Direct: touch where you mean.'); }}>
            <Icon name={touchMode === 'trackpad' ? 'mouse' : 'touch'} size={22} />
          </button>
        {/if}
        <button class="icon" type="button" title={keysOpen ? 'Hide Special Keys' : 'Show Special Keys'} aria-label="Special Keys" aria-pressed={keysOpen}
          onclick={() => { keysOpen = !keysOpen; canvas?.focus(); }}><Icon name="keyboard" size={22} /></button>
        {#if host?.protocol === 'rdp'}
          <button class="icon" type="button" title="Play Sound" aria-label="Play Sound" aria-pressed={!muted}
            onclick={() => { muted = !muted; audio?.resume?.(); }}><Icon name={muted ? 'volume-off' : 'volume'} size={22} /></button>
        {/if}
        {#if host?.protocol === 'rdp' && creds?.options?.microphone}
          <button class="icon" type="button" title={micError || `Send Microphone (${micMuted ? 'muted' : micOn ? 'on' : 'waiting for the computer to ask'})`} aria-label="Send Microphone" aria-pressed={micOn && !micMuted}
            onclick={() => { micMuted = !micMuted; }}><Icon name={micMuted || !micOn ? 'mic-off' : 'mic'} size={22} /></button>
        {/if}
        <button class="icon" type="button" title={isFull ? 'Leave Full Screen' : 'Full Screen'} aria-label="Full Screen" onclick={fullscreen}>
          <Icon name={isFull ? 'fullscreen-exit' : 'fullscreen'} size={22} /></button>
        <button class="icon" type="button" title="More" aria-label="More" aria-expanded={menuOpen} onclick={() => (menuOpen = !menuOpen)}><Icon name="more" size={22} /></button>
      </div>
      {#if menuOpen}
        <div class="menu" role="menu">
          <button class="item" role="menuitemcheckbox" aria-checked={viewOnly} type="button" onclick={() => { viewOnly = !viewOnly; menuOpen = false; say(viewOnly ? 'View only: your mouse, keyboard and clipboard are not sent.' : 'Your mouse, keyboard and clipboard reach the computer again.'); }}>
            <Icon name="eye-view" size={20} />{viewOnly ? 'Take Control' : 'View Only'}</button>
          <button class="item" role="menuitem" type="button" disabled={viewOnly} onclick={() => { ctrlAltDel(); menuOpen = false; }}><Icon name="keyboard" size={20} />Send Ctrl+Alt+Del</button>
          <button class="item" role="menuitem" type="button" disabled={viewOnly} onclick={() => { sendMyClipboard(); menuOpen = false; }}><Icon name="clipboard" size={20} />Send My Clipboard</button>
          {#if clipboardText}<button class="item" role="menuitem" type="button" onclick={() => { copyRemote(); menuOpen = false; }}><Icon name="clipboard" size={20} />Copy the Computer's Clipboard</button>{/if}
          {#if drive}<button class="item" role="menuitem" type="button" onclick={() => { toggleFiles(); menuOpen = false; }}><Icon name="folder" size={20} />Shared Files</button>{/if}
          <hr>
          <button class="item" role="menuitem" type="button" onclick={() => { screenshot(); menuOpen = false; }}><Icon name="camera" size={20} />Save Screenshot</button>
          <button class="item" role="menuitem" type="button" onclick={() => { menuOpen = false; recording ? stopRecording() : startRecording(); }}><Icon name="camera" size={20} />{recording ? 'Stop Recording' : 'Record Session'}</button>
          {#if typeof document !== 'undefined' && document.pictureInPictureEnabled}<button class="item" role="menuitem" type="button" onclick={() => { menuOpen = false; pip(); }}><Icon name="fullscreen" size={20} />Picture-in-Picture</button>{/if}
          <button class="item" role="menuitem" type="button" onclick={() => { info = true; menuOpen = false; }}><Icon name="info" size={20} />Session Info</button>
          <hr>
          <button class="item" role="menuitem" type="button" onclick={() => { menuOpen = false; disconnect(); }}><Icon name="logout" size={20} />Disconnect</button>
        </div>
      {/if}
    {/if}
    {#if recording}<div class="rec" role="status">● REC {recElapsed}</div>{/if}
    {#if reconnecting}<div class="reconnecting" role="status"><span class="spinner small" aria-hidden="true"></span>Connection lost. Reconnecting ({attempts} of 3)…</div>{/if}
    {#if notice}<div class="notice" role="status">{notice}</div>{/if}
    {#if keysOpen}
      <div class="keybar" aria-label="Special keys">
        {#each [['Ctrl', 'ctrl'], ['Alt', 'alt'], ['Shift', 'shift'], ['Win', 'meta']] as [label, m] (m)}
          <button type="button" class:on={mods[m]} aria-pressed={mods[m]} onclick={() => { mods = { ...mods, [m]: !mods[m] }; canvas?.focus(); }}>{label}</button>
        {/each}
        <span class="sep"></span>
        {#each KEYS as [label, k, c] (c)}<button type="button" onclick={() => press(k, c)}>{label}</button>{/each}
        <span class="sep"></span>
        <button type="button" onclick={ctrlAltDel}>Ctrl+Alt+Del</button>
      </div>
    {/if}
{#if filesOpen}
  <aside class="files" aria-label="Shared files">
    <div class="files-head">
      <b>Shared Files</b>
      <span class="muted small">On the computer this is the drive "Periscope". It's deleted when you disconnect.</span>
    </div>
    <label class="button small">Send a File<input type="file" hidden onchange={(e) => { sendFile(e.currentTarget.files); e.currentTarget.value = ''; }}></label>
    {#if sending}<span class="small">Sending {sending.name}: {bytes(sending.done)} of {bytes(sending.total)}</span>{/if}
    {#if driveError}<span class="error small" role="alert">{driveError}</span>{/if}
    <ul>
      {#each files as f (f.name)}
        <li><a href="/api/screen-drive/{drive}/file?name={encodeURIComponent(f.name)}" download={f.name}>{f.name}</a><span class="muted small">{bytes(f.size)}</span><button class="button small" type="button" onclick={() => removeFile(f.name)}>Delete</button></li>
      {:else}
        <li class="muted">Nothing yet. Files the computer saves to the Periscope drive show up here.</li>
      {/each}
    </ul>
  </aside>
{/if}
  {/if}
</div>

{#if info}
  <Modal title="Session Info" onClose={() => (info = false)}>
    {#snippet children(close)}
      <dl class="info">
        <dt>Computer</dt><dd>{host?.label}</dd>
        <dt>Address</dt><dd>{host?.address}:{host?.port}</dd>
        <dt>Protocol</dt><dd>{host?.protocol?.toUpperCase()}</dd>
        {#if host?.username}<dt>Username</dt><dd>{host.username}</dd>{/if}
        <dt>Desktop</dt><dd>{size.width} × {size.height}</dd>
        <dt>Picture</dt><dd>{stats.fps} fps · {stats.kbps >= 1000 ? `${(stats.kbps / 1000).toFixed(1)} Mb/s` : `${stats.kbps} kb/s`} from the server</dd>
        <dt>Connection</dt><dd>Through the server{host?.protocol === 'rdp' ? ', encrypted (TLS)' : ''}</dd>
      </dl>
      <div class="row"><button class="button primary" type="button" onclick={close}>Close</button></div>
    {/snippet}
  </Modal>
{/if}

{#if waking}
  <WakeFlow {host} mode="connect" ask={false} onDone={(r) => { waking = false; if (r === 'up' || r === 'anyway') connect(null); }} />
{/if}

<style>
  .head { display: flex; align-items: baseline; gap: 14px; flex-wrap: wrap; margin-bottom: 16px; }
  h1 { margin: 0; font-size: 22px; }
  .link { background: none; border: 0; color: var(--accent); font: inherit; cursor: pointer; padding: 0; }
  .card { display: flex; flex-direction: column; gap: 14px; max-width: 520px; padding: 24px; border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--surface); }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: 13px; font-weight: 600; }
  .field .hint { font-size: 12.5px; font-weight: 400; color: var(--text-3); }
  .warn { display: flex; flex-direction: column; gap: 8px; padding: 14px; border: 1px solid var(--asleep, #c80); border-radius: var(--radius); }
  .warn code { font-size: 12.5px; overflow-wrap: anywhere; }
  .row { display: flex; gap: 8px; flex-wrap: wrap; }
  .check { display: flex; gap: 8px; align-items: flex-start; font-size: 14px; }
  .small { font-size: 13px; }
  .button.small { height: 32px; padding: 0 12px; font-size: 13px; white-space: nowrap; }
  .info { display: grid; grid-template-columns: auto 1fr; gap: 8px 16px; margin: 0 0 16px; }
  .info dt { color: var(--text-3); }
  .info dd { margin: 0; overflow-wrap: anywhere; }

  /* The viewer fills the window, dark whatever the theme, as the app's session
     screen and the agent's browser viewer do. */
  .viewer { display: none; position: fixed; inset: 0; z-index: 40; flex-direction: column; background: #0b0f14; color: #e8edf3; }
  .viewer.on { display: flex; }
  .holder { flex: 1; min-height: 0; display: flex; align-items: center; justify-content: center; overflow: hidden; }
  canvas { max-width: 100%; max-height: 100%; outline: none; touch-action: none; }
  canvas.hidden { display: none; }
  canvas.view-only { cursor: not-allowed !important; }
  .connecting { position: absolute; inset: 0; display: flex; align-items: center; justify-content: center; gap: 14px; flex-wrap: wrap; }
  .rec { position: absolute; top: 18px; left: 14px; z-index: 2; padding: 4px 10px; border-radius: 999px; background: rgba(21, 27, 36, 0.94); border: 1px solid #5a2b2b; color: #ff6b6b; font: 600 13px system-ui, sans-serif; font-variant-numeric: tabular-nums; }
  .reconnecting { position: absolute; left: 50%; bottom: 24px; transform: translateX(-50%); z-index: 2; display: flex; align-items: center; gap: 10px; padding: 10px 16px; border-radius: 12px;
    background: rgba(21, 27, 36, 0.96); border: 1px solid #2d3745; box-shadow: 0 10px 30px rgba(0, 0, 0, 0.45); font-size: 14px; }
  .tab { position: absolute; top: 0; left: 50%; transform: translateX(-50%); width: 64px; height: 12px; padding: 0; border: 0;
    border-radius: 0 0 10px 10px; background: rgba(69, 214, 198, 0.55); cursor: pointer; z-index: 2; }
  .tab:hover, .tab:focus-visible { background: #45d6c6; }
  .bar { position: absolute; top: 14px; left: 50%; transform: translateX(-50%); display: flex; align-items: center; gap: 2px; padding: 4px;
    border-radius: 14px; background: rgba(21, 27, 36, 0.96); border: 1px solid #2d3745; box-shadow: 0 10px 30px rgba(0, 0, 0, 0.45); z-index: 2; max-width: calc(100vw - 16px); }
  .icon { display: inline-flex; align-items: center; justify-content: center; width: 40px; height: 40px; padding: 0; border: 0; border-radius: 10px;
    background: transparent; color: #e8edf3; cursor: pointer; }
  .icon:hover, .icon[aria-expanded='true'], .icon[aria-pressed='true'] { background: #1c2430; }
  .icon:focus-visible, .item:focus-visible, .tab:focus-visible, .keybar button:focus-visible { outline: 2px solid #45d6c6; outline-offset: 2px; }
  .menu { position: absolute; top: 66px; left: 50%; transform: translateX(-50%); min-width: 260px; max-width: calc(100vw - 16px); padding: 6px 0; border-radius: 12px;
    background: #151b24; border: 1px solid #2d3745; box-shadow: 0 14px 40px rgba(0, 0, 0, 0.5); z-index: 3; max-height: calc(100dvh - 90px); overflow-y: auto; overscroll-behavior: contain; touch-action: pan-y; -webkit-overflow-scrolling: touch;
    padding-bottom: calc(6px + env(safe-area-inset-bottom));
    scrollbar-width: thin; scrollbar-color: #2d3745 transparent;
    /* A soft edge shows when there is more above or below to scroll to. */
    background:
      linear-gradient(#151b24 30%, rgba(21, 27, 36, 0)) top / 100% 28px no-repeat local,
      linear-gradient(rgba(21, 27, 36, 0), #151b24 70%) bottom / 100% 28px no-repeat local,
      radial-gradient(farthest-side at 50% 0, rgba(0, 0, 0, 0.5), rgba(0, 0, 0, 0)) top / 100% 12px no-repeat scroll,
      radial-gradient(farthest-side at 50% 100%, rgba(0, 0, 0, 0.5), rgba(0, 0, 0, 0)) bottom / 100% 12px no-repeat scroll,
      #151b24; }
  .item { display: flex; align-items: center; gap: 14px; width: 100%; min-height: 44px; padding: 0 16px; border: 0; background: transparent; color: #e8edf3;
    font: inherit; font-size: 14px; text-align: left; cursor: pointer; }
  .item:hover:not(:disabled) { background: #1c2430; }
  .item:disabled { opacity: 0.4; cursor: default; }
  .menu hr { margin: 6px 0; border: 0; border-top: 1px solid #1f2732; }
  .notice { position: absolute; top: 74px; left: 50%; transform: translateX(-50%); max-width: calc(100vw - 32px); padding: 8px 14px; border-radius: 10px;
    background: rgba(21, 27, 36, 0.94); border: 1px solid #2d3745; box-shadow: 0 10px 30px rgba(0, 0, 0, 0.45); pointer-events: none; z-index: 2; font-size: 14px; text-align: center; }
  .keybar { display: flex; gap: 6px; padding: 6px 8px calc(6px + env(safe-area-inset-bottom)); overflow-x: auto; background: rgba(16, 21, 28, 0.94);
    border-top: 1px solid #1f2732; flex: none; -webkit-overflow-scrolling: touch; }
  .keybar button { flex: none; min-width: 44px; height: 38px; padding: 0 10px; border: 1px solid #2d3745; border-radius: 8px; background: #151b24; color: #e8edf3;
    font: 600 13px system-ui, sans-serif; touch-action: manipulation; cursor: pointer; }
  .keybar button.on { background: #1d6f66; border-color: #45d6c6; color: #fff; }
  .keybar .sep { flex: none; width: 1px; background: #2d3745; margin: 4px 2px; }
  .files { position: absolute; top: 74px; right: 12px; width: min(380px, calc(100vw - 24px)); max-height: calc(100vh - 100px); overflow: auto; z-index: 2;
    display: flex; flex-direction: column; gap: 10px; padding: 14px 16px; border: 1px solid #2d3745; border-radius: 12px; background: #151b24; color: #e8edf3;
    box-shadow: 0 14px 40px rgba(0, 0, 0, 0.5); }
  .files-head { display: flex; flex-direction: column; gap: 2px; }
  .files ul { margin: 0; padding: 0; list-style: none; max-height: 200px; overflow: auto; border: 1px solid #2d3745; border-radius: 10px; }
  .files li { display: flex; gap: 12px; align-items: center; padding: 6px 12px; border-bottom: 1px solid #1f2732; flex-wrap: wrap; }
  .files li:last-child { border-bottom: 0; }
  .files li a { flex: 1 1 160px; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; color: #e8edf3; text-decoration: none; }
  .files li a:hover { color: #45d6c6; }
  .files :global(.muted) { color: #8d96a0; }
</style>
