<!-- A remote desktop (VNC or RDP) to a saved host, in a canvas: the server runs
     the connection and sends the pictures; the pointer and keys go back. Asks
     how to sign in each time (nothing is kept), and about a certificate the
     first time. -->
<script>
  import { api } from '../lib/api.js';
  import PasswordInput from '../lib/PasswordInput.svelte';
  import { scancode, keysym } from '../lib/keys.js';

  let { id, onBack } = $props();
  let host = $state(null);
  let stage = $state('form');
  let username = $state('');
  let password = $state('');
  let domain = $state('');
  let useDrive = $state(true);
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

  $effect(() => {
    api('GET', '/hosts').then((r) => {
      host = r.hosts.find((h) => h.id === id) ?? null;
      if (host) {
        username = host.username;
        document.title = `${host.label} · Remote Desktop`;
      } else error = 'No such host.';
    }).catch((e) => (error = e.message));
    return () => close();
  });

  function close() {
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

  function connect(trust) {
    error = '';
    ask = null;
    stage = 'connecting';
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
        username, password, domain, trust: trust ?? null, drive: host?.protocol === 'rdp' && useDrive,
        width: Math.round(box?.width || 1280), height: Math.round(box?.height || 720),
      }));
    };
    socket.onmessage = (e) => {
      if (typeof e.data === 'string') {
        const m = JSON.parse(e.data);
        if (m.type === 'ready') {
          if (stage !== 'screen') {
            stage = 'screen';
            password = '';
            queueMicrotask(() => { canvas?.focus(); watchSize(); });
          }
          resizeTo(m.width, m.height);
        } else if (m.type === 'size') resizeTo(m.width, m.height);
        else if (m.type === 'clipboard') clipboardText = m.text;
        else if (m.type === 'drive') { drive = m.token; loadFiles(); }
        else if (m.type === 'hostkey') { ask = m; stage = 'form'; }
        else if (m.type === 'error') { error = m.error; stage = stage === 'screen' ? 'ended' : 'form'; }
        else if (m.type === 'closed') stage = 'ended';
      } else {
        const data = e.data;
        queue = queue.then(() => draw(data)).catch(() => {});
      }
    };
    socket.onclose = () => { if (stage === 'screen') stage = 'ended'; else if (stage === 'connecting') { stage = 'form'; error ||= 'The connection closed.'; } };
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
  function pointer(e) {
    buttons = e.buttons;
    send({ t: 'p', ...at(e), b: e.buttons });
  }
  function wheel(e) {
    e.preventDefault();
    send({ t: 'w', ...at(e), dx: Math.sign(e.deltaX), dy: Math.sign(e.deltaY) });
  }
  function key(e, down) {
    // The page's own shortcuts stay with the page only when it isn't focused.
    e.preventDefault();
    send({ t: 'k', sym: keysym(e), code: scancode(e), down });
  }
  function paste(e) {
    const t = e.clipboardData?.getData('text');
    if (t) { e.preventDefault(); send({ t: 'c', text: t }); }
  }
  async function copyRemote() {
    try { await navigator.clipboard.writeText(clipboardText); } catch {}
  }
  function ctrlAltDel() {
    for (const [code, sym] of [[0x1d, 0xffe3], [0x38, 0xffe9], [0xe053, 0xffff]]) send({ t: 'k', sym, code, down: true });
    for (const [code, sym] of [[0xe053, 0xffff], [0x38, 0xffe9], [0x1d, 0xffe3]]) send({ t: 'k', sym, code, down: false });
  }
</script>

<header class="head">
  <button class="link" type="button" onclick={() => { close(); onBack(); }}>&larr; Computers</button>
  <h1>{host?.label ?? 'Remote Desktop'}</h1>
  {#if host}<span class="muted">{host.protocol.toUpperCase()} · {host.username ? `${host.username}@` : ''}{host.address}{host.port !== (host.protocol === 'rdp' ? 3389 : 5900) ? `:${host.port}` : ''}</span>{/if}
  {#if stage === 'screen'}
    <span class="tools">
      <button class="button small" type="button" onclick={ctrlAltDel}>Ctrl+Alt+Del</button>
      {#if clipboardText}<button class="button small" type="button" onclick={copyRemote}>Copy Remote Clipboard</button>{/if}
      {#if host?.protocol === 'rdp'}
        <button class="button small" type="button" aria-pressed={!muted} onclick={() => { muted = !muted; audio?.resume?.(); }}>{muted ? 'Sound Off' : 'Sound On'}</button>
      {/if}
      {#if drive}<button class="button small" type="button" aria-pressed={filesOpen} onclick={toggleFiles}>Files</button>{/if}
      <button class="button small" type="button" onclick={() => { close(); stage = 'ended'; }}>Disconnect</button>
    </span>
  {/if}
</header>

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
    {/if}
    {#if host.protocol === 'rdp'}
      <label class="check"><input type="checkbox" bind:checked={useDrive}> Share a folder for this session (a drive named Periscope on the computer, and Files here)</label>
    {/if}
    <span class="muted small">Nothing you type here is kept. It goes to the server only to sign in.</span>
    {#if error}<p class="error" role="alert">{error}</p>{/if}
    <div><button class="button primary">Connect</button></div>
  </form>
{:else if stage === 'connecting'}
  <p class="muted">Connecting…</p>
{:else if stage === 'ended'}
  <p>The session ended.{error ? ` ${error}` : ''}</p>
  <div class="row"><button class="button primary" type="button" onclick={() => { close(); error = ''; stage = 'form'; }}>Connect Again</button></div>
{/if}
{#if filesOpen}
  <aside class="files" aria-label="Session files">
    <div class="files-head">
      <b>Session Files</b>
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
<div class="holder" class:hidden={stage !== 'screen' && stage !== 'connecting'} bind:this={holder}>
  <canvas
    bind:this={canvas}
    tabindex="0"
    aria-label="Remote desktop"
    class:hidden={stage !== 'screen'}
    onpointermove={pointer}
    onpointerdown={(e) => { canvas.focus(); canvas.setPointerCapture(e.pointerId); pointer(e); }}
    onpointerup={pointer}
    onwheel={wheel}
    oncontextmenu={(e) => e.preventDefault()}
    onkeydown={(e) => key(e, true)}
    onkeyup={(e) => key(e, false)}
    onpaste={paste}
  ></canvas>
</div>

<style>
  .head { display: flex; align-items: baseline; gap: 14px; flex-wrap: wrap; margin-bottom: 16px; }
  h1 { margin: 0; font-size: 22px; }
  .tools { display: flex; gap: 8px; margin-left: auto; }
  .link { background: none; border: 0; color: var(--accent); font: inherit; cursor: pointer; padding: 0; }
  .card { display: flex; flex-direction: column; gap: 14px; max-width: 520px; padding: 24px; border: 1px solid var(--border); border-radius: 14px; background: var(--surface); }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: 13px; font-weight: 600; }
  .field input { height: 44px; padding: 0 12px; border-radius: var(--radius); border: 1px solid var(--border-strong); background: var(--surface); color: var(--text); font-size: 15px; font-weight: 400; }
  .warn { display: flex; flex-direction: column; gap: 8px; padding: 14px; border: 1px solid var(--asleep, #c80); border-radius: var(--radius); }
  .warn code { font-size: 12.5px; overflow-wrap: anywhere; }
  .row { display: flex; gap: 8px; flex-wrap: wrap; }
  .holder { height: min(78vh, 900px); border-radius: 12px; background: #0b0f14; overflow: hidden; display: flex; align-items: center; justify-content: center; }
  .holder.hidden, canvas.hidden { display: none; }
  canvas { max-width: 100%; max-height: 100%; outline: none; touch-action: none; }
  .files { display: flex; flex-direction: column; gap: 10px; margin-bottom: 12px; padding: 14px 16px; border: 1px solid var(--border); border-radius: var(--radius); background: var(--surface); }
  .files-head { display: flex; flex-direction: column; gap: 2px; }
  .files ul { margin: 0; padding: 0; list-style: none; max-height: 200px; overflow: auto; border: 1px solid var(--border); border-radius: var(--radius); }
  .files li { display: flex; gap: 12px; align-items: center; padding: 6px 12px; border-bottom: 1px solid var(--border); flex-wrap: wrap; }
  .files li:last-child { border-bottom: 0; }
  .files li a { flex: 1 1 160px; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; color: var(--text); text-decoration: none; }
  .files li a:hover { color: var(--accent); }
  .check { display: flex; gap: 8px; align-items: flex-start; font-size: 14px; }
  .small { font-size: 13px; }
  .button.small { height: 32px; padding: 0 12px; font-size: 13px; white-space: nowrap; }
</style>
