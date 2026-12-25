<!-- A help link, opened by the person being helped: no sign-in, nothing
     installed. They run one command, allow their helper in when their
     computer asks, and close it when they're done. At /help alone, they
     type the nine-digit code their helper read out, and it's the same. -->
<script>
  import { t } from '../lib/i18n.js';
  import Spinner from '../lib/Spinner.svelte';
  import { api } from '../lib/api.js';
  import Copy from '../lib/Copy.svelte';
  import Icon from '../lib/Icon.svelte';
  import Logo from '../lib/Logo.svelte';
  import { server } from '../lib/server.svelte.js';
  import { REPO } from '../lib/support.js';
  import { HelpDevice, controlFrom, enrolledWith } from '../lib/help-device.js';
  import { toast } from '../lib/toast.svelte.js';
  import { applyDraw, clearFrom, drawerName, newBoard, nextChange, prune } from '../lib/draw.js';
  import { paintBoard } from '../lib/draw-paint.js';
  import { badgeText, chatAlert, chatNotifier, chime, deliveryState, linkParts, metaLine, seenToSend, showMeta, typingAfter, typingShown, typingToSend } from '../lib/chat.js';

  let { token: given } = $props();
  let token = $state(given);
  let info = $state(null);
  let error = $state('');

  $effect(() => {
    if (!token) return;
    api('GET', `/join/${encodeURIComponent(token)}`)
      .then((i) => (info = i))
      .catch((e) => (error = e.status === 404 ? 'missing' : e.message));
  });

  // The code, as it's typed: digits only, in threes.
  let code = $state('');
  let codeError = $state('');
  let checking = $state(false);
  const digits = $derived(code.replace(/\D/g, '').slice(0, 9));
  function typed(e) {
    codeError = '';
    const d = e.target.value.replace(/\D/g, '').slice(0, 9);
    code = d.match(/.{1,3}/g)?.join(' ') ?? '';
  }
  async function useCode(e) {
    e.preventDefault();
    checking = true;
    codeError = '';
    try {
      const r = await api('POST', '/help-code', { code: digits });
      // Its own address now, so a reload stays here.
      history.replaceState(null, '', `/help/${r.token}`);
      token = r.token;
    } catch (err) {
      codeError = err.message;
    }
    checking = false;
  }

  const command = $derived(`curl -fsSL ${location.origin}/help/${token}/run.sh | sh`);
  const ua = navigator.userAgent;
  // Control as well as watching where Periscope Agent runs (help-device.js
  // controlFrom): Windows and Linux. A Chromebook, a Mac or a phone shares
  // its screen in the browser instead.
  const control = controlFrom(ua);
  const linux = control === 'linux';
  // An Android phone gets help through the app (Get Help), which this link
  // opens.
  const android = /Android/.test(ua);
  const appLink = $derived(`periscope://help?link=${encodeURIComponent(`${location.origin}/help/${token}`)}`);

  // A computer's browser shares its screen to be helped, watch-only, as a
  // help device of its own (help-device.js): any computer, nothing run.
  const canShare = !android && !!navigator.mediaDevices?.getDisplayMedia;
  const pipOk = 'documentPictureInPicture' in window;
  // Enrolled before a reload: it carries on, though its link reads used.
  const resumable = $derived(!!token && enrolledWith(token));
  let device = $state(null);
  let phase = $state('');
  let by = $state('');
  let asking = $state(null);
  let shareError = $state('');
  let starting = $state(false);
  let stream = $state(null);
  let size = $state([16, 9]);
  // The conversation with the helper, as a session's chat (chat.js): Sent,
  // Seen and typing both ways; written before anyone's in, it waits.
  let chats = $state([]);
  let typing = $state('');
  let seenByThem = $state(null);
  let seenSaid = null;
  let typingUntil = $state(0);
  let typingTimer = 0;
  let typingSaid = { on: false, at: 0 };
  let lastBy = $state('');
  let now = $state(Date.now());
  let unread = $state(0);
  let chatMenu = $state(null);
  let point = $state(null);
  let panel = $state();
  let popped = $state(false);
  const ended = $derived(phase === 'ended-here' || phase === 'ended-helper');
  // Control as well, from watching: Periscope Help on Windows, the command
  // on Linux, with a new link of the same helper's (no new code). Once it's
  // on, the helper is told where (a Connect away for them).
  const windows = control === 'windows';
  // Once they've been helped (Windows or Linux, which Periscope Agent runs
  // on): an install link to keep it, asked for while this is enrolled, and
  // offered when the session ends. Nothing is installed unless they choose.
  let keep = $state(null);
  let keepDeclined = $state(false);
  $effect(() => {
    if (phase !== 'watching' || keep || !control || !device) return;
    device.keepLink().then((k) => (keep = k)).catch(() => {});
  });
  let handing = $state(null);
  let handoffError = $state('');
  let handedOver = $state(false);
  let handoffBusy = $state(false);
  async function startHandoff() {
    handoffError = '';
    handoffBusy = true;
    try {
      handing = await device.handoff();
    } catch (err) {
      handoffError = err.message;
    }
    handoffBusy = false;
  }
  $effect(() => {
    if (!handing || handedOver || ended) return;
    const link = handing.token;
    const timer = setInterval(async () => {
      try {
        const i = await api('GET', `/join/${encodeURIComponent(link)}`);
        if (i.online && i.device && !handedOver) {
          handedOver = true;
          device?.handedOver(i.device);
        } else if (!i.used && !i.usable) {
          // Ran out before it was opened: the button again, for a new one.
          handing = null;
          handoffError = t('helpHandoffExpired');
        }
      } catch { /* tried again in a moment */ }
    }, 2000);
    return () => clearInterval(timer);
  });

  async function share() {
    shareError = '';
    starting = true;
    let s;
    try {
      s = await navigator.mediaDevices.getDisplayMedia({
        video: { frameRate: { ideal: 30, max: 30 } },
        audio: false,
        selfBrowserSurface: 'exclude',
        surfaceSwitching: 'include',
      });
    } catch {
      starting = false;
      shareError = t('helpScreenCouldntShare');
      return;
    }
    const { width = 16, height = 9 } = s.getVideoTracks()[0].getSettings();
    size = [width, height];
    stream = s;
    const d = new HelpDevice(token, s, {
      state: (st) => {
        phase = st;
        if (st !== 'asking') asking = null;
        // Watching: whoever's in now (a second helper asked about and
        // turned away leaves the first one's name).
        if (st === 'watching' && d?.viewer?.by) by = d.viewer.by;
      },
      ask: (a) => {
        asking = a;
        by = a.by;
      },
      chat: (c) => {
        chats = [...chats, { ...c, acked: true }];
        typingUntil = typingAfter(typingUntil, 'message', Date.now());
        // Out of sight (they're mostly in another window): a soft chime and
        // the system's notification.
        const alert = chatAlert({ open: true, front: inSight(), sound: true });
        if (alert.chime) chime();
        if (alert.notify) {
          unread += 1;
          notes.show(unread > 1 ? t('chatNewMessages', { count: unread }) : c.from, unread > 1 ? `${c.from}: ${c.text}` : c.text);
        }
        saySeen();
      },
      chatAck: (id) => (chats = chats.map((m) => (m.mine && m.id === id ? { ...m, acked: true } : m))),
      chatSeen: (id) => (seenByThem = id),
      typing: (on) => {
        now = Date.now();
        typingUntil = typingAfter(typingUntil, on ? 'on' : 'off', now);
        clearTimeout(typingTimer);
        if (on) typingTimer = setTimeout(() => (now = Date.now()), typingUntil - now + 10);
      },
      sent: (ids) => (chats = chats.map((m) => (ids.includes(m.id) ? { ...m, waiting: false } : m))),
      point: (p) => (point = { ...p, n: (point?.n ?? 0) + 1 }),
      draw: helperDraws,
      drawGone: (who) => { clearFrom(board, who); repaint(); },
    });
    try {
      await d.start(api);
      device = d;
    } catch (err) {
      d.dispose();
      for (const tr of s.getTracks()) tr.stop();
      stream = null;
      shareError = err.message;
    }
    starting = false;
  }

  function answer(yes) {
    device?.answer(yes);
    asking = null;
  }

  // The chat is in sight: this tab in front, or popped out beside their work.
  const inSight = () => popped || (document.visibilityState === 'visible' && document.hasFocus());
  const notes = chatNotifier();
  function saySeen() {
    if (!inSight()) return;
    unread = 0;
    notes.close();
    const id = seenToSend(chats, seenSaid);
    if (id) { seenSaid = id; device?.seen(id); }
  }
  $effect(() => {
    const front = () => saySeen();
    document.addEventListener('visibilitychange', front);
    addEventListener('focus', front);
    addEventListener('blur', front);
    return () => { document.removeEventListener('visibilitychange', front); removeEventListener('focus', front); removeEventListener('blur', front); };
  });
  // Who's written to, and named while what's written waits for them.
  $effect(() => { if (by && phase === 'watching') lastBy = by; });
  const others = $derived(chats.filter((m) => !m.mine));
  const delivery = $derived(deliveryState(chats, seenByThem, true));
  const lastMine = $derived(chats.findLastIndex((m) => m.mine));
  const lastWaiting = $derived(lastMine >= 0 && !!chats[lastMine].waiting);
  const theyType = $derived(phase === 'watching' && typingShown(typingUntil, now));
  // Unread while they're in another window: counted in the tab's title.
  $effect(() => {
    if (!unread) return;
    const was = document.title;
    document.title = `(${badgeText(unread)}) ${was}`;
    return () => (document.title = was);
  });
  const clock = (at) => new Date(at * 1000).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });

  function chatTyped() {
    const r = typingToSend(typingSaid, typing, Date.now());
    typingSaid = r.state;
    if (r.send !== null) device?.typing(r.send);
  }

  function send(e) {
    e?.preventDefault();
    const m = device?.say(typing);
    if (!m) return;
    chats = [...chats, { ...m, mine: true, from: '', acked: false }];
    notes.ask();
    typing = '';
    chatTyped();
  }

  // Enter sends; Shift+Enter is a new line.
  function keys(e) {
    if (e.key === 'Enter' && !e.shiftKey && !e.isComposing) send(e);
  }

  // Copy Text: a right click, or a long press on a phone.
  function menuFor(e, m) {
    if (e.target.closest('a')) return;
    e.preventDefault();
    chatMenu = { m, x: Math.min(e.clientX, innerWidth - 160), y: Math.min(e.clientY, innerHeight - 56) };
  }
  async function copyText() {
    const text = chatMenu?.m.text;
    chatMenu = null;
    try { await navigator.clipboard.writeText(text); toast(t('chatCopied')); } catch { /* not allowed */ }
  }

  // While they're asked, the tab says so (it's often behind their work).
  $effect(() => {
    if (!asking) return;
    const was = document.title;
    document.title = t('getHelpAskTitle', { by: asking.by });
    return () => (document.title = was);
  });

  // A ring where the helper points, for a few seconds.
  $effect(() => {
    if (!point) return;
    const n = point.n;
    const timer = setTimeout(() => { if (point?.n === n) point = null; }, 3000);
    return () => clearTimeout(timer);
  });

  // The helper drawing (draw.js): their strokes over the picture of what's
  // shared, on this page only (a browser can't draw over other windows,
  // said once), with "{name} is drawing" while they do.
  const board = newBoard();
  let layer = null, frame = 0, wake = 0;
  let drawer = $state('');
  let drawerShown = $state(false);
  let pageOnly = $state('');
  let drawerTimer = 0;
  function helperDraws(m, by) {
    // The person, without their device, as the agent's pill says it.
    const who = drawerName(by);
    applyDraw(board, m, by, performance.now());
    repaint();
    if (m.s == null) return;
    drawer = who;
    drawerShown = true;
    if (!pageOnly) pageOnly = who;
    clearTimeout(drawerTimer);
    drawerTimer = setTimeout(() => (drawerShown = false), 1500);
  }
  // Painted in the window it's in (popped out, the small one), when
  // something changes and each frame only while something fades.
  function repaint() {
    const win = layer?.ownerDocument.defaultView;
    if (win && !frame) frame = win.requestAnimationFrame(paintLayer);
  }
  function paintLayer() {
    frame = 0;
    clearTimeout(wake);
    if (!layer) return;
    const win = layer.ownerDocument.defaultView;
    const t = performance.now();
    prune(board, t);
    const dpr = win.devicePixelRatio || 1;
    const w = layer.clientWidth, h = layer.clientHeight;
    const pw = Math.round(w * dpr), ph = Math.round(h * dpr);
    if (layer.width !== pw || layer.height !== ph) { layer.width = pw; layer.height = ph; }
    const g = layer.getContext('2d');
    g.setTransform(1, 0, 0, 1, 0, 0);
    g.clearRect(0, 0, pw, ph);
    g.setTransform(dpr, 0, 0, dpr, 0, 0);
    paintBoard(g, board, t, { left: 0, top: 0, w, h });
    const next = nextChange(board, t);
    if (next == null) return;
    if (next - t <= 20) frame = win.requestAnimationFrame(paintLayer);
    else wake = setTimeout(repaint, next - t);
  }
  function drawLayer(node) {
    layer = node;
    const ro = new ResizeObserver(() => { frame = 0; repaint(); });
    ro.observe(node);
    repaint();
    return { destroy() { ro.disconnect(); if (layer === node) layer = null; clearTimeout(wake); } };
  }

  // The latest message in view.
  let chatList = $state();
  $effect(() => {
    if (chats.length && chatList) chatList.scrollTop = chatList.scrollHeight;
  });

  // What they share, shaped as the picture really is (a screen's first
  // reported size can be another).
  function media(node, s) {
    node.srcObject = s;
    const shaped = () => node.videoWidth && (size = [node.videoWidth, node.videoHeight]);
    node.addEventListener('resize', shaped);
    return { update: (n) => (node.srcObject = n), destroy: () => node.removeEventListener('resize', shaped) };
  }

  // Pop Out (Chrome and Edge): the panel in a small window over their other
  // apps, so they see the question, the helper's pointing and messages
  // while they work; back in the page when it's closed.
  async function popOut() {
    const w = await documentPictureInPicture.requestWindow({ width: 380, height: 560 });
    for (const el of document.querySelectorAll('style, link[rel="stylesheet"]')) w.document.head.append(el.cloneNode(true));
    for (const a of document.documentElement.attributes) w.document.documentElement.setAttribute(a.name, a.value);
    w.document.title = document.title;
    w.document.body.classList.add('pip');
    const home = panel.parentNode;
    const next = panel.nextSibling;
    w.document.body.append(panel);
    popped = true;
    w.addEventListener('pagehide', () => {
      home.insertBefore(panel, next);
      popped = false;
    });
  }
</script>

<main>
  <div class="brand">
    <Logo size={36} /><span>Periscope</span>
    {#if server.name}<span class="server">{server.name}</span>{/if}
  </div>
  <section class="card">
    {#if !token}
      <h1>{t('helpGetHelpTitle')}</h1>
      <p class="muted">{t('helpTypeCode')}</p>
      <form class="code" onsubmit={useCode}>
        <input aria-label={t('helpCodeField')} inputmode="numeric" autocomplete="one-time-code" placeholder="000 000 000" value={code}
          oninput={typed}>
        <button class="button primary" disabled={checking || digits.length < 9}>{t('commonContinue')}</button>
      </form>
      {#if codeError}<p class="error" role="alert">{codeError}</p>{/if}
    {:else if error === 'missing' || (info && !info.help)}
      <h1>{t('joinLinkBadTitle')}</h1>
      <p class="muted">{t('helpLinkBadBody')}</p>
    {:else if error}
      <p class="error" role="alert">{error}</p>
    {:else if !info}
      <Spinner />
    {:else if device || ended}
      <!-- Sharing: the question, what they see with where the helper
           points, messages, and Stop; popped out over their apps where the
           browser can. -->
      {#if popped}<p class="muted">{t('helpScreenPoppedOut')}</p>{/if}
      <div class="share" bind:this={panel}>
        {#if ended}
          <h1>{t('getHelpEndedTitle')}</h1>
          <p class="muted">{phase === 'ended-here' ? t('getHelpEndedHere') : t('getHelpEndedHelper', { inviter: info.inviter })}</p>
          {#if keep && !keepDeclined}
            <div class="keep">
              <h2>{t('helpKeepTitle')}</h2>
              <p class="muted">{t('helpKeepBody', { inviter: info.inviter })}</p>
              <div class="row">
                <button class="button" type="button" onclick={() => (keepDeclined = true)}>{t('helpKeepNo')}</button>
                <a class="button primary" href={keep.url}>{t('helpKeepButton')}</a>
              </div>
            </div>
          {/if}
        {:else}
          <div class="status" role="status">
            {#if asking}
              <h2>{t('getHelpAskTitle', { by: asking.by })}</h2>
              <p class="muted">{t('getHelpAskBody')}</p>
              <p class="hint">{t('helpReportNoticeShort')}</p>
              <div class="pair mono">{asking.code}</div>
              <div class="row">
                <button class="button" type="button" onclick={() => answer(false)}>{t('getHelpDeny')}</button>
                <button class="button primary" type="button" onclick={() => answer(true)}>{t('getHelpAllow')}</button>
              </div>
            {:else if phase === 'watching'}
              <h2>{t('getHelpWatchingTitle', { by })}</h2>
              <p class="muted">{t('getHelpWatchingViewOnly')}</p>
              {#if pageOnly}<p class="note drawNote">{t('drawPageOnly', { name: pageOnly })}</p>{/if}
              {#if handedOver}
                <p class="note">{t('helpHandoffRunning', { inviter: info.inviter })}</p>
              {:else if handing && windows}
                <div class="step"><span class="n">1</span><p>{t('helpWindowsStepDownload')}</p></div>
                <a class="button primary" href={handing.exe} download="Periscope-Help.exe"><Icon name="download-simple" />{t('helpWindowsDownload')}</a>
                <div class="step"><span class="n">2</span><p>{t('helpWindowsStepWarning')}</p></div>
                <div class="step"><span class="n">3</span><p>{t('helpScreenStepAllow', { inviter: info.inviter })}</p></div>
                <p class="hint">{t('helpWindowsNothingInstalled')}</p>
              {:else if handing}
                <div class="step"><span class="n">1</span><p>{t('helpHandoffStepCommand')}</p></div>
                <Copy label={t('helpCommandField')} value={handing.command} />
                <div class="step"><span class="n">2</span><p>{t('helpStepAllow', { inviter: info.inviter })}</p></div>
                <p class="hint">{t('helpLinuxNothingInstalled')}</p>
              {:else if (windows && info.windows_app) || linux}
                <button class="button start" type="button" disabled={handoffBusy} onclick={startHandoff}><Icon name="hand-grabbing" />{t('helpScreenControlInstead', { inviter: info.inviter })}</button>
                {#if handoffError}<p class="error" role="alert">{handoffError}</p>{/if}
              {/if}
            {:else if phase === 'lost'}
              <h2 class="waiting"><span class="spinner small" aria-hidden="true"></span>{t('helpScreenLost')}</h2>
            {:else}
              <h2 class="waiting"><span class="spinner small" aria-hidden="true"></span>{t('getHelpWaitingTitle', { inviter: info.inviter })}</h2>
              <p class="muted">{t('helpScreenWaitingBody')}</p>
            {/if}
          </div>
          {#if stream}
            <div class="preview" style="aspect-ratio: {size[0]} / {size[1]}" aria-label={t('helpScreenPreview', { by: by || info.inviter })}>
              <video use:media={stream} autoplay muted playsinline></video>
              <canvas class="drawLayer" use:drawLayer aria-hidden="true"></canvas>
              {#if point}
                {#key point.n}<span class="ring" style="left: {point.x * 100}%; top: {point.y * 100}%"></span>{/key}
              {/if}
              {#if drawer}<span class="drawing" class:on={drawerShown} role="status">{t('drawIsDrawing', { name: drawer })}</span>{/if}
            </div>
          {/if}
          {#if (device && !ended) || chats.length}
            <div class="chat" aria-label={t('sessionChat')}>
              <div class="messages" bind:this={chatList} aria-live="polite">
                {#each chats as c, i (c.id)}
                  {#if showMeta(chats[i - 1], c)}
                    <span class="meta" class:mine={c.mine}>{metaLine(c.mine ? t('sessionChatYou') : c.from, clock(c.at))}</span>
                  {/if}
                  <p class="message" class:mine={c.mine} oncontextmenu={(e) => menuFor(e, c)}>{#each linkParts(c.text) as [kind, text, href]}{#if kind === 'a'}<a {href} title={href} target="_blank" rel="noopener noreferrer">{text}</a>{:else}{text}{/if}{/each}</p>
                  {#if i === lastMine && (lastWaiting || delivery)}
                    <span class="state" class:seen={!lastWaiting && delivery === 'seen'}>{lastWaiting ? (lastBy ? t('chatWaitingFor', { name: lastBy }) : t('chatWaitingSomeone')) : (delivery === 'seen' ? t('chatSeen') : delivery === 'sent' ? t('chatSent') : t('sessionChatSending'))}</span>
                  {/if}
                {:else}
                  <p class="hint">{t('getHelpNoChat')}</p>
                {/each}
                {#if theyType}
                  <span class="dots" role="img" aria-label={t('chatTyping', { name: by })}><i></i><i></i><i></i></span>
                {/if}
              </div>
              <form class="say" onsubmit={send}>
                <textarea rows="1" maxlength="2000" aria-label={t('chatMessageTo', { name: by || info.inviter })} placeholder={t('chatMessageTo', { name: by || info.inviter })} bind:value={typing} oninput={chatTyped} onkeydown={keys}></textarea>
                <button class="button send" type="submit" aria-label={t('sessionChatSend')} title={t('sessionChatSend')} disabled={!typing.trim()}><Icon name="paper-plane-right" /></button>
              </form>
            </div>
            {#if chatMenu}
              <!-- svelte-ignore a11y_no_static_element_interactions, a11y_click_events_have_key_events -->
              <div class="menuShade" onclick={() => (chatMenu = null)} oncontextmenu={(e) => { e.preventDefault(); chatMenu = null; }}></div>
              <div class="chatMenu" role="menu" style="left: {chatMenu.x}px; top: {chatMenu.y}px">
                <!-- svelte-ignore a11y_autofocus -->
                <button type="button" role="menuitem" autofocus onclick={copyText} onkeydown={(e) => e.key === 'Escape' && (chatMenu = null)}><Icon name="copy" />{t('chatCopy')}</button>
              </div>
            {/if}
          {/if}
          <div class="row">
            {#if pipOk && !popped}
              <button class="button" type="button" title={t('helpScreenPopOutHint', { by: by || info.inviter })} onclick={popOut}><Icon name="picture-in-picture" />{t('helpScreenPopOut')}</button>
            {/if}
            <button class="button danger" type="button" onclick={() => device?.stop()}><Icon name="stop-fill" />{t('getHelpStopSharing')}</button>
          </div>
        {/if}
      </div>
    {:else if info.used && !resumable}
      <h1>{t('joinUsedTitle')}</h1>
      <p class="muted">{t('helpUsedBody', { inviter: info.inviter })}</p>
    {:else if !info.usable && !resumable}
      <h1>{t('joinExpiredTitle')}</h1>
      <p class="muted">{t('helpExpiredBody', { inviter: info.inviter })}</p>
    {:else}
      <h1>{t('helpFromTitle', { inviter: info.inviter })}</h1>
      <p class="muted">{android ? t('helpPhoneBody', { inviter: info.inviter }) : canShare ? t('helpScreenBody', { inviter: info.inviter }) : t('helpFromBody', { inviter: info.inviter })}</p>
      <!-- With the chat only where a computer is helped: a phone or a browser being helped sends none. -->
      <p class="hint report">{android || canShare ? t('helpReportNoticeShort') : t('helpReportNotice')}</p>

      {#if android}
        <div class="step">
          <span class="n">1</span>
          <p>{t('helpPhoneStepApp')}</p>
        </div>
        <!-- From this server when it has the app (Deploy lists it), so no
             account anywhere is needed; otherwise from its releases. -->
        {#if info.android_app}
          <a class="button" href="/downloads/periscope-android.apk" download="Periscope.apk"><Icon name="download-simple" />{t('helpPhoneGetApp')}</a>
          <p class="hint">{t('helpPhoneInstallHint')}</p>
        {:else}
          <a class="button" href="{REPO}/releases" target="_blank" rel="noopener"><Icon name="download-simple" />{t('helpPhoneGetApp')}</a>
        {/if}
        <div class="step">
          <span class="n">2</span>
          <p>{t('helpPhoneStepOpen')}</p>
        </div>
        <a class="button primary" href={appLink}>{t('helpPhoneOpen')}</a>
        <div class="step">
          <span class="n">3</span>
          <p>{t('helpPhoneStepAllow', { inviter: info.inviter })}</p>
        </div>
        <div class="step">
          <span class="n">4</span>
          <p>{t('helpPhoneStepStop', { inviter: info.inviter })}</p>
        </div>
      {:else if canShare}
        <div class="step">
          <span class="n">1</span>
          <p>{t('helpScreenStepShare', { inviter: info.inviter })}</p>
        </div>
        <button class="button primary start" type="button" disabled={starting} onclick={share}><Icon name="monitor" />{t('helpScreenShare')}</button>
        {#if shareError}<p class="error" role="alert">{shareError}</p>{/if}
        <div class="step">
          <span class="n">2</span>
          <p>{t('helpScreenStepAllow', { inviter: info.inviter })}</p>
        </div>
        {#if windows && info.windows_app && !resumable}
          <!-- On Windows, control too, with Periscope Help (nothing installed). -->
          <details class="control">
            <summary>{t('helpScreenControlInstead', { inviter: info.inviter })}</summary>
            <div class="step"><span class="n">1</span><p>{t('helpWindowsStepDownload')}</p></div>
            <a class="button" href="/help/{token}/Periscope-Help.exe" download="Periscope-Help.exe"><Icon name="download-simple" />{t('helpWindowsDownload')}</a>
            <div class="step"><span class="n">2</span><p>{t('helpWindowsStepWarning')}</p></div>
            <div class="step"><span class="n">3</span><p>{t('helpScreenStepAllow', { inviter: info.inviter })}</p></div>
            <p class="hint">{t('helpWindowsNothingInstalled')}</p>
          </details>
        {/if}
        {#if linux && !resumable}
          <!-- On Linux, control too, with the one command. -->
          <details class="control">
            <summary>{t('helpScreenControlInstead', { inviter: info.inviter })}</summary>
            <div class="step">
              <span class="n">1</span>
              <p>{t('helpStepTerminal')}</p>
            </div>
            <Copy label={t('helpCommandField')} value={command} />
            <div class="step">
              <span class="n">2</span>
              <p>{t('helpStepAllow', { inviter: info.inviter })}</p>
            </div>
            <div class="step">
              <span class="n">3</span>
              <p>{t('helpStepClose', { inviter: info.inviter })}</p>
            </div>
            <p class="hint">{t('helpLinuxNothingInstalled')}</p>
          </details>
        {/if}
      {:else if linux}
        <div class="step">
          <span class="n">1</span>
          <p>{t('helpStepTerminal')}</p>
        </div>
        <Copy label={t('helpCommandField')} value={command} />
        <div class="step">
          <span class="n">2</span>
          <p>{t('helpStepAllow', { inviter: info.inviter })}</p>
        </div>
        <div class="step">
          <span class="n">3</span>
          <p>{t('helpStepClose', { inviter: info.inviter })}</p>
        </div>
        <p class="hint">{t('helpLinuxNothingInstalled')}</p>
      {:else}
        <div class="note">
          <Icon name="terminal" />
          <p>{window.isSecureContext ? t('helpScreenUnsupported') : t('helpScreenNeedsHttps', { inviter: info.inviter })}</p>
        </div>
      {/if}
      <p class="hint">{t('helpWorksOnceHour')}</p>
    {/if}
  </section>
</main>

<style>
  main { min-height: 100%; display: flex; flex-direction: column; align-items: center; gap: 28px; padding: 56px var(--s4); }
  .brand { display: flex; align-items: center; gap: var(--s3); font-size: var(--fs-title); font-weight: 700; flex-wrap: wrap; justify-content: center; }
  .server { padding-left: var(--s3); border-left: 1px solid var(--border-strong); font-weight: 500; color: var(--text-2); }
  .card { width: min(580px, 100%); display: flex; flex-direction: column; gap: 18px; padding: var(--s6);
    border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); }
  .step { display: flex; gap: var(--s3); align-items: flex-start; }
  .n { flex-shrink: 0; display: inline-flex; align-items: center; justify-content: center; width: 26px; height: 26px;
    border-radius: 50%; background: var(--accent-muted); color: var(--accent); font-size: var(--fs-meta); font-weight: 700; }
  .note { display: flex; gap: var(--s3); padding: 14px; border-radius: var(--r-md); background: var(--raised); color: var(--text-2); }
  .note :global(svg) { flex-shrink: 0; color: var(--accent); }
  .hint { font-size: var(--fs-meta); color: var(--text-3); }
  .code { display: flex; gap: var(--s3); flex-wrap: wrap; }
  .code input { flex: 1 1 180px; min-width: 0; height: 56px; padding: 0 var(--s4); border-radius: var(--r-md); border: 1px solid var(--border);
    background: var(--field); color: var(--text); font-family: var(--mono); font-size: clamp(20px, 6vw, 28px); letter-spacing: 3px; text-align: center; }
  .code input:focus { outline: 2px solid transparent; border-color: var(--accent); box-shadow: inset 0 0 0 0.5px var(--accent); }
  .code .button { height: 56px; }
  a.button { align-self: flex-start; }
  .start { align-self: flex-start; }
  .error { color: var(--danger); }
  .control { display: flex; flex-direction: column; gap: 18px; padding-top: var(--s2); border-top: 1px solid var(--border); }
  .control summary { cursor: pointer; font-weight: 600; padding: var(--s2) 0; }
  .control[open] { display: flex; }
  .control[open] > :global(*) + :global(*) { margin-top: 14px; }
  .share { display: flex; flex-direction: column; gap: var(--s4); min-width: 0; }
  .keep { display: flex; flex-direction: column; gap: var(--s2); padding-top: var(--s4); border-top: 1px solid var(--border); }
  .keep h2 { margin: 0; font-size: var(--fs-title); }
  .status { display: flex; flex-direction: column; gap: var(--s2); }
  .status h2 { margin: 0; font-size: var(--fs-title); text-wrap: balance; }
  .waiting { display: flex; align-items: center; gap: var(--s3); }
  .pair { font-size: clamp(28px, 8vw, 40px); font-weight: 700; letter-spacing: 4px; color: var(--accent); text-align: center;
    padding: var(--s3); border-radius: var(--r-md); background: var(--canvas); border: 1px solid var(--border); }
  .row { display: flex; gap: var(--s3); flex-wrap: wrap; justify-content: flex-end; }
  .preview { position: relative; width: 100%; max-width: 100%; border-radius: var(--r-md); overflow: hidden; background: #000; }
  .preview video { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: fill; }
  .drawLayer { position: absolute; inset: 0; width: 100%; height: 100%; pointer-events: none; }
  .drawing { position: absolute; top: var(--s3); left: 50%; transform: translateX(-50%); max-width: calc(100% - 24px); box-sizing: border-box;
    padding: 5px 12px; border-radius: 999px; border: 1px solid #30353d; background: rgb(29 32 37 / 0.84); color: #eceae4;
    font: 600 12px/16px var(--font); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; pointer-events: none;
    opacity: 0; transition: opacity var(--move) var(--ease); }
  .drawing.on { opacity: 1; }
  .drawNote { margin: 0; font-size: var(--fs-meta); }
  @media (prefers-reduced-motion: reduce) { .drawing { transition: none; } }
  .ring { position: absolute; width: 44px; height: 44px; margin: -22px 0 0 -22px; border-radius: 50%; border: 4px solid var(--accent);
    box-shadow: 0 0 0 3px rgb(0 0 0 / 0.5), inset 0 0 0 2px rgb(0 0 0 / 0.5); animation: ring 1s ease-out 3; pointer-events: none; }
  @keyframes ring { from { transform: scale(1.8); opacity: 0.2; } 40% { transform: scale(1); opacity: 1; } to { transform: scale(1); opacity: 1; } }
  @media (prefers-reduced-motion: reduce) { .ring { animation: none; } }
  /* As the app's and the viewer's chat (ChatThread, #chatPanel). */
  .chat { display: flex; flex-direction: column; border: 1px solid var(--border); border-radius: 16px; background: var(--surface); overflow: hidden; }
  .messages { display: flex; flex-direction: column; max-height: 320px; min-height: 96px; overflow-y: auto; padding: var(--s3); }
  .messages .hint { margin: auto 0; }
  .meta, .state { font-size: 12px; line-height: 16px; color: var(--text-3); margin: var(--s3) var(--s1) var(--s1); align-self: flex-start; }
  .meta:first-child { margin-top: 0; }
  .meta.mine, .state { align-self: flex-end; }
  .state { margin: var(--s1) var(--s1) 0; }
  .state.seen { color: var(--online); }
  .message { margin: var(--s1) 0 0; padding: var(--s2) var(--s3); border-radius: 16px 16px 16px 6px; background: var(--high); overflow-wrap: anywhere;
    white-space: pre-wrap; align-self: flex-start; max-width: 82%; font-size: 14px; line-height: 20px; }
  .meta + .message { margin-top: 0; }
  .message.mine { align-self: flex-end; background: var(--accent-muted); border-radius: 16px 16px 6px 16px; }
  .message a { color: var(--accent); text-decoration: underline; text-underline-offset: 2px; }
  .dots { align-self: flex-start; display: flex; gap: 4px; padding: 12px 14px; margin-top: var(--s2); background: var(--high); border-radius: 16px 16px 16px 6px; }
  .dots i { width: 6px; height: 6px; border-radius: 50%; background: var(--text-3); animation: dot 1.2s infinite var(--ease); }
  .dots i:nth-child(2) { animation-delay: 0.15s; }
  .dots i:nth-child(3) { animation-delay: 0.3s; }
  @keyframes dot { 0%, 60%, 100% { opacity: 0.35; transform: none; } 30% { opacity: 1; transform: translateY(-2px); } }
  @media (prefers-reduced-motion: reduce) { .dots i { animation: none; } }
  .say { display: flex; gap: var(--s2); align-items: flex-end; padding: 10px var(--s3) var(--s3); border-top: 1px solid var(--border); }
  .say textarea { flex: 1; min-width: 0; min-height: 40px; max-height: 140px; field-sizing: content; resize: none; box-sizing: border-box; padding: 9px var(--s3);
    border-radius: var(--r-md); border: 1px solid var(--border-strong); background: var(--field); color: var(--text); font: inherit; font-size: var(--fs-body); }
  .say textarea:focus { outline: 2px solid transparent; border-color: var(--accent); box-shadow: inset 0 0 0 0.5px var(--accent); }
  .say .send { flex: none; width: 40px; height: 40px; padding: 0; border-radius: 12px; justify-content: center; background: var(--accent-fill); border-color: var(--accent-fill); color: var(--on-accent); }
  .say .send:disabled { background: var(--high); border-color: var(--high); color: var(--text-3); }
  .menuShade { position: fixed; inset: 0; z-index: 9; }
  .chatMenu { position: fixed; z-index: 10; padding: var(--s1); border-radius: var(--r-md); background: var(--raised); border: 1px solid var(--border-strong); box-shadow: var(--shadow-md); }
  .chatMenu button { display: flex; align-items: center; gap: var(--s3); font: inherit; color: var(--text); background: none; border: 0; padding: var(--s2) var(--s3);
    border-radius: var(--r-sm); cursor: pointer; min-height: 40px; }
  .chatMenu button:hover, .chatMenu button:focus-visible { background: var(--high); }
  :global(body.pip) { margin: 0; padding: var(--s4); background: var(--surface); }
  :global(body.pip) .share { gap: var(--s3); }
  @media (max-width: 520px) { .card { padding: 22px 18px; } }
  /* A phone: the code on its own line, all nine digits in sight, then Continue. */
  @media (max-width: 480px) { .code { flex-direction: column; } .code input, .code .button { flex: none; width: 100%; } }
</style>
