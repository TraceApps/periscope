// A browser being helped: the help page shares this computer's screen
// (getDisplayMedia) with the helper as a help device of its own, in the
// same protocol as Periscope Agent and the phone's Get Help, so the
// helper's app and browser viewer see it as any computer being helped, one
// they can only watch (and point at). Enrolled with the help link, signed
// in on /api/agent, a WebRTC answer to each connect, then the help lines on
// the viewer's data channel (periscope-stream's wire.rs and host.rs).

/// Back within this long, the same viewer is let straight in again, as a
/// phone or computer being helped does (host.rs BACK_WITHIN).
export const BACK_WITHIN = 30_000;
/// How long the person has to answer before it counts as a no.
export const JOINING_WITHIN = 180_000;
/// How long a helper taken over from is kept from taking it back by
/// itself (host.rs REPLACED_FOR).
export const REPLACED_FOR = 600_000;
/// How often the connection's quality goes to the viewer: its silence for
/// 3.5 s ends the session.
export const QUALITY_EVERY = 2_000;

/// The system, from the browser's own words: the id picks its logo, as an
/// agent's os-release ID does.
export function osOf(ua) {
  if (/Windows/.test(ua)) return { id: 'windows', name: 'Windows' };
  if (/CrOS/.test(ua)) return { id: 'chromeos', name: 'ChromeOS' };
  if (/Macintosh|Mac OS X/.test(ua)) return { id: 'macos', name: 'macOS' };
  if (/Linux|X11/.test(ua)) return { id: 'linux', name: 'Linux' };
  return { id: null, name: 'Computer' };
}

/// How this computer can be controlled as well as watched, where Periscope
/// Agent runs: 'windows' (Periscope Help) or 'linux' (the one command).
/// Null anywhere else: a Mac, a phone, and a Chromebook (whose browser says
/// X11, though the agent doesn't run on ChromeOS), which share their screen
/// in the browser.
export function controlFrom(ua) {
  if (/Android/.test(ua)) return null;
  const os = osOf(ua).id;
  return os === 'windows' || os === 'linux' ? os : null;
}

/// Which browser, by its usual name.
export function browserOf(ua) {
  if (/Edg\//.test(ua)) return 'Edge';
  if (/OPR\//.test(ua)) return 'Opera';
  if (/Firefox\//.test(ua)) return 'Firefox';
  if (/Chrome\//.test(ua)) return 'Chrome';
  if (/Safari\//.test(ua)) return 'Safari';
  return 'Browser';
}

/// What this device is, as an agent's About says it: to watch and point
/// at, chat, and nothing else (no control, files or clipboard).
export function aboutFor(ua) {
  const os = osOf(ua);
  const browser = browserOf(ua);
  return {
    id: os.id,
    name: os.name,
    host: `${browser} on ${os.name}`,
    encoder: browser,
    chat: true,
    // Sent, Seen and typing both ways (the viewer acknowledges what's
    // said from here; seen and typing go either way).
    chat_live: true,
    files: false,
    moves: false,
    points: true,
    // The helper's drawing shows on this page (draw.js), not in the
    // shared picture: each viewer draws its own strokes itself.
    draws: true,
    draws_in_picture: false,
    // Leave a Note isn't offered: a page being helped has nowhere to keep
    // a note for after the session.
    notes: false,
    limits: ['control', 'files', 'clipboard'],
  };
}

/// An SDP's sha-256 fingerprint, upper case, as both ends compare it.
export function fingerprintOf(sdp) {
  const m = /a=fingerprint:sha-256 ([0-9A-Fa-f:]+)/.exec(sdp ?? '');
  return m ? m[1].toUpperCase() : '';
}

export function ufragOf(sdp) {
  const m = /a=ice-ufrag:(\S+)/.exec(sdp ?? '');
  return m ? m[1] : '';
}

/// The six digits both ends show while the person decides (identity.rs
/// pairing_code): from the device's and the viewer's fingerprints and this
/// connection's ufrags, so someone in between shows a different one.
export async function pairingCode(agent, viewer, session) {
  const data = new TextEncoder().encode(`periscope-pair|${agent}|${viewer}|${session}`);
  const d = new Uint8Array(await crypto.subtle.digest('SHA-256', data));
  const n = (((d[0] << 24) >>> 0) + (d[1] << 16) + (d[2] << 8) + d[3]) % 1_000_000;
  return `${String(Math.floor(n / 1000)).padStart(3, '0')} ${String(n % 1000).padStart(3, '0')}`;
}

/// The relay's addresses the server put in the offer ("ip port"): a
/// connection through one of them is relayed.
export function relayAddrs(offer) {
  const out = new Set();
  for (const m of (offer ?? '').matchAll(/a=candidate:psrelay\d* \d+ udp \d+ (\S+) (\d+) typ host/g)) out.add(`${m[1]} ${m[2]}`);
  return out;
}

/// How the connection is doing, graded as a device grades it (host.rs).
export function level(rtt, loss) {
  if (loss > 50) return 'poor';
  if (loss > 10 || (rtt != null && rtt > 150)) return 'fair';
  return 'good';
}

/// The quality line: rtt in ms (or null), loss per mille, kbps and fps of
/// the picture, and which way it goes.
export function qualityLine({ rtt, loss, kbps, fps, path }) {
  return `q ${JSON.stringify({ level: level(rtt, loss), rtt, loss, kbps, full_kbps: kbps, fps, full_fps: fps, side: null, path })}`;
}

/// The browser's codecs with H.264 first (packetization-mode 1, the
/// constrained baseline profile first of those): the app decodes H.264
/// only. The rest stay, after, for a browser viewer.
export function preferH264(codecs) {
  const rank = (c) => {
    if (!/h264/i.test(c.mimeType)) return 3;
    const fmtp = c.sdpFmtpLine ?? '';
    if (!/packetization-mode=1/.test(fmtp)) return 2;
    return /profile-level-id=42e0/i.test(fmtp) ? 0 : 1;
  };
  return codecs.map((c, i) => [rank(c), i, c]).sort((a, b) => a[0] - b[0] || a[1] - b[1]).map((x) => x[2]);
}

/// What a viewer's input channel's label says (host.rs label_says): its
/// tab ("i", empty from a viewer before tab names) and whether it takes
/// over at once ("take=1", Connect Anyway on a new connection).
export function labelSays(label) {
  let instance = '';
  let take = false;
  const at = String(label ?? '').indexOf('?');
  if (at >= 0) {
    for (const pair of label.slice(at + 1).split(/[&?]/)) {
      const [k, v] = pair.split('=');
      if (k === 'i' && v !== undefined && v.length <= 64 && /^[A-Za-z0-9-]*$/.test(v)) instance = v;
      else if (k === 'take' && v === '1') take = true;
    }
  }
  return { instance, take };
}

/// A newcomer while a helper watches, once its channel says who it is
/// (host.rs newcomer): 'back' (the same helper, same tab, on a new
/// connection: in at once, nobody told), 'door' (asked about as anyone is:
/// Connect Anyway, or a viewer from before tab names), 'replaced' (taken
/// over from lately, and trying again by itself: told so) or 'ask' (one
/// helper at a time: Cancel or Connect Anyway, see busyLine); [same]: the
/// same device as the one watching. [old] and [n]: { fp, by, instance }.
export function newcomer(old, n, take, wasReplaced) {
  const same = old.fp === n.fp;
  if (same && old.by === n.by && old.instance === n.instance) return { kind: 'back', same };
  if (!n.instance || take) return { kind: 'door', same };
  if (wasReplaced) return { kind: 'replaced', same };
  return { kind: 'ask', same };
}

/// The In Use question for a newcomer while [who] helps (wire.rs
/// Hello::Busy): one helper at a time (16), on the same device (1).
export function busyLine(same, who) {
  return `h busy ${(same ? 1 : 0) | 16} ${who}`;
}

/// The lines in a message on the input channel (several may come joined).
export function linesOf(text) {
  return String(text).split('\n').filter(Boolean);
}

const wsBase = () => `${location.protocol === 'https:' ? 'wss' : 'ws'}://${location.host}`;

/// The certificate this browser is known by for [token], kept so a reload
/// keeps it (the helper's app pins it); a new one if it can't be.
async function certificateFor(token) {
  const fresh = () => RTCPeerConnection.generateCertificate({ name: 'ECDSA', namedCurve: 'P-256' });
  let db;
  try {
    db = await new Promise((resolve, reject) => {
      const r = indexedDB.open('periscope-help', 1);
      r.onupgradeneeded = () => r.result.createObjectStore('certificates');
      r.onsuccess = () => resolve(r.result);
      r.onerror = () => reject(r.error);
    });
    const kept = await new Promise((resolve) => {
      const r = db.transaction('certificates').objectStore('certificates').get(token);
      r.onsuccess = () => resolve(r.result);
      r.onerror = () => resolve(null);
    });
    if (kept && kept.expires > Date.now()) return kept;
    const cert = await fresh();
    db.transaction('certificates', 'readwrite').objectStore('certificates').put(cert, token);
    return cert;
  } catch {
    return fresh();
  } finally {
    db?.close();
  }
}

/// Its sha-256 fingerprint, as SDP and the server write it.
function certFingerprint(cert) {
  const f = cert.getFingerprints?.().find((x) => x.algorithm === 'sha-256');
  return f ? f.value.toUpperCase() : '';
}

const keyFor = (token) => `periscope-help:${token}`;

/// Whether this browser was already enrolled with [token] (a reload while
/// it's being helped): it carries on rather than asking for a used link.
export function enrolledWith(token) {
  try {
    return !!JSON.parse(sessionStorage.getItem(keyFor(token)) ?? 'null');
  } catch {
    return false;
  }
}

/// A chat line from the viewer ("c" and its JSON), as what it is:
/// {ack: id} (a message from here got there), {seen: id} (it, and all
/// before it, was shown to them), {typing: bool}, a message {id, text},
/// or null for anything else.
export function chatLine(l) {
  let c;
  try { c = JSON.parse(l.slice(2)); } catch { return null; }
  if (!c || typeof c !== 'object') return null;
  if (typeof c.ack === 'string') return { ack: c.ack };
  if (typeof c.seen === 'string') return { seen: c.seen };
  if (typeof c.typing === 'boolean') return { typing: c.typing };
  if (typeof c.text === 'string') return { id: typeof c.id === 'string' ? c.id : null, text: c.text };
  return null;
}

/// A drawing line from the viewer ("D" and its JSON: a stroke's batch,
/// {undo}, {clear} or {keep}), as its object, or null for anything else.
export function drawLine(l) {
  let d;
  try { d = JSON.parse(l.slice(2)); } catch { return null; }
  return d && typeof d === 'object' && !Array.isArray(d) ? d : null;
}

/// One help session from this browser. [on] gets what the page shows:
/// state(s) ('connecting', 'waiting', 'asking', 'watching', 'lost',
/// 'ended-here', 'ended-helper'), ask({by, code}) answered with
/// answer(true or false), chat({id, from, text, at, mine}) for theirs,
/// chatAck(id), chatSeen(id), typing(on), sent(ids) (messages that waited,
/// gone now someone's in), point({x, y}), draw(message, by) (the helper
/// drawing, see drawLine), drawGone(by) (they left: their strokes go), and
/// error(message).
export class HelpDevice {
  constructor(token, stream, on) {
    this.token = token;
    this.stream = stream;
    this.track = stream.getVideoTracks()[0];
    this.on = on;
    this.about = aboutFor(navigator.userAgent);
    this.viewer = null;
    // A newcomer while someone watches: it waits beside them, asked "one
    // helper at a time" until it chooses Connect Anyway (host.rs next).
    this.next = null;
    // Helpers taken over from lately: { fp, by, instance, at }.
    this.replaced = [];
    this.asking = null;
    this.last = null;
    this.stopped = false;
    this.failures = 0;
    this.chats = new Set();
    // Written with nobody watching: sent, in order, when someone's in.
    this.waiting = [];
    // Kept sharp (text), at its whole size: the viewer checks the picture's
    // size against what it's told.
    if ('contentHint' in this.track) this.track.contentHint = 'detail';
    // The browser's own Stop Sharing.
    this.track.addEventListener('ended', () => this.stop());
    // A worker's tick keeps time while this tab is hidden (as it is while
    // they work in another window), where a page's timers are slowed.
    this.ticker = new Worker(new URL('./help-tick.js', import.meta.url));
    this.ticker.onmessage = () => this.tick();
  }

  /// Enrolls (or picks up where a reload left off) and connects.
  async start(api) {
    this.cert = await certificateFor(this.token);
    let kept = null;
    try { kept = JSON.parse(sessionStorage.getItem(keyFor(this.token)) ?? 'null'); } catch { /* none kept */ }
    if (!kept) {
      const r = await api('POST', '/enroll', { token: this.token, fingerprint: certFingerprint(this.cert), name: this.about.host, about: this.about });
      kept = { device: r.device, secret: r.secret };
      try { sessionStorage.setItem(keyFor(this.token), JSON.stringify(kept)); } catch { /* lasts this page only */ }
    }
    this.credentials = `${kept.device}.${kept.secret}`;
    this.connect();
  }

  /// A state from the connection to the server: never over the question
  /// while it's up (the person still answers it).
  linkState(s) {
    if (!this.asking) this.on.state(s);
  }

  connect() {
    if (this.stopped) return;
    this.linkState(this.viewer?.in ? 'watching' : this.failures ? 'lost' : 'connecting');
    const ws = new WebSocket(`${wsBase()}/api/agent`, ['periscope-agent', `auth.${this.credentials}`]);
    this.ws = ws;
    ws.onopen = () => {
      this.failures = 0;
      ws.send(JSON.stringify({ type: 'hello', about: this.about, agent: { version: 'browser', runs_as: 'help', browser: true }, machine: {} }));
      if (this.viewer?.in) ws.send(JSON.stringify({ type: 'status', viewer: this.viewer.by }));
      else this.linkState('waiting');
    };
    ws.onmessage = (e) => {
      let m;
      try { m = JSON.parse(e.data); } catch { return; }
      if (m.type === 'connect') this.arrive(m).catch((err) => this.refuse(m.id, err));
      // End Session on the server: whoever is watching is dropped; the
      // person here still decides who comes back.
      else if (m.type === 'disconnect') {
        if (this.next) this.gone(this.next, true);
        if (this.viewer) this.gone(this.viewer);
      }
    };
    ws.onclose = () => {
      if (this.ws !== ws || this.stopped) return;
      this.failures += 1;
      this.retry();
    };
  }

  /// The socket dropped: still enrolled, it reconnects; removed (the helper
  /// ended it), it's over.
  async retry() {
    if (!this.viewer?.in) this.linkState('lost');
    await new Promise((r) => setTimeout(r, Math.min(15_000, 1000 * 2 ** Math.min(this.failures - 1, 4))));
    if (this.stopped) return;
    try {
      const r = await fetch('/api/agent', { headers: { Authorization: `Bearer ${this.credentials}` } });
      if (r.status === 401 || r.status === 410) return this.end('ended-helper');
    } catch { /* the network: try again */ }
    this.connect();
  }

  refuse(id, err) {
    try {
      this.ws?.send(JSON.stringify({ type: 'refused', id, error: String(err?.message ?? err) }));
    } catch { /* the socket's gone; the server times it out */ }
  }

  /// Still the one connected, or the newcomer beside them.
  live(v) {
    return !v.closed && (this.viewer === v || this.next === v);
  }

  /// A viewer's offer: answered with this screen, one viewer at a time.
  /// Nothing of the screen is sent until the person allows it (letIn).
  /// While someone watches, the newcomer waits beside them and is asked
  /// (one helper at a time) once its channel says who it is (decide).
  async arrive(m) {
    if (this.stopped) throw new Error('Stopped.');
    const pc = new RTCPeerConnection({
      certificates: [this.cert],
      bundlePolicy: 'max-bundle',
      iceServers: (m.stun ?? []).length ? [{ urls: m.stun.map((s) => `stun:${s}`) }] : [],
    });
    const v = { pc, by: m.by, offer: m.offer, fp: fingerprintOf(m.offer), instance: '', take: false, relays: relayAddrs(m.offer), in: false, channel: null, sender: null, sent: null };
    // Decided before anything is awaited: two arriving together can't
    // both think they're the one.
    const old = this.viewer;
    if (old?.in && !old.closed) {
      // Someone watching: the newcomer waits beside them; a newer one
      // takes its place there.
      const before = this.next;
      this.next = v;
      if (before) {
        this.send(before, 'e replaced');
        this.gone(before, true);
      }
    } else {
      // Nobody in yet: the newest takes the place at once.
      this.viewer = v;
      if (old) this.replace(old);
    }
    try {
      await pc.setRemoteDescription({ type: 'offer', sdp: m.offer });
      // The screen takes the viewer's video, and nothing else is sent: its
      // track goes on only once they're let in.
      const sender = pc.addTrack(this.track, this.stream);
      await sender.replaceTrack(null);
      v.sender = sender;
      for (const t of pc.getTransceivers()) {
        if (t.sender === sender) {
          const codecs = globalThis.RTCRtpReceiver?.getCapabilities?.('video')?.codecs;
          if (codecs && t.setCodecPreferences) {
            try { t.setCodecPreferences(preferH264(codecs)); } catch { /* the browser's own order */ }
          }
        } else if (t.receiver.track.kind === 'audio' && !t.sender.track) {
          t.direction = 'inactive';
        }
      }
      pc.ondatachannel = (e) => this.channel(v, e.channel);
      pc.onconnectionstatechange = () => {
        if (['failed', 'closed'].includes(pc.connectionState)) this.gone(v);
      };
      await pc.setLocalDescription(await pc.createAnswer());
      // No trickle: every way in, in the one answer.
      await new Promise((resolve) => {
        if (pc.iceGatheringState === 'complete') return resolve();
        pc.addEventListener('icegatheringstatechange', () => pc.iceGatheringState === 'complete' && resolve());
        setTimeout(resolve, 3000);
      });
      try {
        const p = sender.getParameters();
        p.degradationPreference = 'maintain-resolution';
        if (p.encodings?.[0]) p.encodings[0].maxBitrate = 6_000_000;
        await sender.setParameters(p);
      } catch { /* the browser's own */ }
      if (!this.live(v) || this.stopped) throw new Error('Another connection took its place.');
      this.ws.send(JSON.stringify({ type: 'answer', id: m.id, sdp: pc.localDescription.sdp }));
    } catch (err) {
      this.gone(v, true);
      throw err;
    }
  }

  /// A viewer another has taken the place of: told so (and given a moment
  /// for it to arrive), so it doesn't come straight back.
  replace(old) {
    this.send(old, 'e replaced');
    old.answer?.(false);
    setTimeout(() => this.gone(old, true), 300);
  }

  channel(v, ch) {
    // Files and pointer moves aren't offered (About says so).
    if (ch.label === 'files' || ch.label === 'moves') return ch.close();
    v.channel = ch;
    Object.assign(v, labelSays(ch.label));
    ch.binaryType = 'arraybuffer';
    ch.onmessage = (e) => typeof e.data === 'string' && linesOf(e.data).forEach((l) => this.line(v, l));
    ch.onclose = () => this.gone(v);
    const go = () => (this.next === v ? this.decide(v) : this.ask(v));
    if (ch.readyState === 'open') go();
    else ch.onopen = go;
  }

  /// The newcomer beside the one watching, once its channel says who it
  /// is (host.rs decide_next): straight in if it's them again, told it was
  /// replaced if it was and tries again by itself, asked "one helper at a
  /// time" (Cancel or Connect Anyway), or, having chosen Connect Anyway,
  /// asked about here as anyone is; the one watching goes on until then.
  decide(n) {
    if (this.next !== n || n.closed || n.asked || this.stopped) return;
    const old = this.viewer;
    if (!old?.in || old.closed) {
      // The one watching went meanwhile: the newcomer's the one.
      this.next = null;
      this.viewer = n;
      return this.ask(n);
    }
    const now = Date.now();
    this.replaced = this.replaced.filter((r) => now - r.at < REPLACED_FOR);
    const key = (r) => r.fp === n.fp && r.by === n.by && r.instance === n.instance;
    const d = newcomer(old, n, n.take, this.replaced.some(key));
    if (d.kind === 'back') {
      // The same helper, same tab, on a new connection: in its place,
      // nobody told.
      this.next = null;
      this.viewer = n;
      this.gone(old, true);
      return this.ask(n);
    }
    if (d.kind === 'replaced') {
      this.send(n, d.same ? 'e replaced tab' : 'e replaced');
      setTimeout(() => this.gone(n, true), 200);
      return;
    }
    if (d.kind === 'ask') {
      if (n.busyTold) return;
      n.busyTold = true;
      this.send(n, busyLine(d.same, old.by));
      // No answer in time: told so, not dropped without a word.
      clearTimeout(n.waitTimer);
      n.waitTimer = setTimeout(() => {
        if (this.next !== n || n.closed || n.asked) return;
        this.send(n, 'e unanswered');
        setTimeout(() => this.gone(n, true), 200);
      }, JOINING_WITHIN);
      return;
    }
    this.replaced = this.replaced.filter((r) => !key(r));
    n.asked = true;
    this.ask(n);
  }

  /// The newcomer was allowed in: the one watching gives way, told so,
  /// and kept from taking it back by itself for a while.
  takeOver(n) {
    const old = this.viewer;
    this.next = null;
    this.viewer = n;
    if (!old || old.closed) return;
    const same = old.fp === n.fp;
    this.replaced.push({ fp: old.fp, by: old.by, instance: old.instance, at: Date.now() });
    this.send(old, same ? 'e replaced tab' : 'e replaced');
    old.answer?.(false);
    setTimeout(() => this.gone(old, true), 300);
  }

  /// Asked first, with the code both screens show; the same viewer back
  /// within BACK_WITHIN comes straight in.
  async ask(v) {
    if (!this.live(v)) return;
    const viewerFp = fingerprintOf(v.offer);
    const back = this.last && this.last.fp === viewerFp && this.last.by === v.by && Date.now() - this.last.at < BACK_WITHIN;
    if (back) return this.letInNow(v);
    this.send(v, 'h wait');
    const answer = v.pc.localDescription.sdp;
    const code = await pairingCode(fingerprintOf(answer), viewerFp, `${ufragOf(v.offer)}|${ufragOf(answer)}`);
    if (!this.live(v)) return;
    let late = 0;
    const yes = await new Promise((resolve) => {
      v.answer = resolve;
      late = setTimeout(() => resolve(false), JOINING_WITHIN);
      this.asking = v;
      this.on.state('asking');
      this.on.ask({ by: v.by, code });
    });
    clearTimeout(late);
    v.answer = null;
    if (this.asking === v) this.asking = null;
    if (!this.live(v)) {
      // Gone or replaced while asked: the question goes with it.
      if (!this.asking && !this.stopped) this.on.state(this.viewer?.in ? 'watching' : 'waiting');
      return;
    }
    if (!yes) {
      this.send(v, 'h denied');
      setTimeout(() => this.gone(v, true), 500);
      // A newcomer turned away: the one watching goes on.
      this.on.state(this.viewer?.in && this.viewer !== v ? 'watching' : 'waiting');
      return;
    }
    this.letInNow(v);
  }

  /// In: a newcomer beside the one watching takes their place first.
  letInNow(v) {
    if (this.next === v) this.takeOver(v);
    this.letIn(v);
  }

  /// The person's answer to the question on screen: for the viewer it names.
  answer(yes) {
    this.asking?.answer?.(yes);
  }

  letIn(v) {
    v.in = true;
    const { width = 0, height = 0 } = this.track.getSettings();
    // Now the screen goes.
    v.sender?.replaceTrack(this.track).catch(() => {});
    this.send(v, 'h ok');
    // As a device introduces itself (host.rs): its screen, what it is, no
    // pointer of its own (it's in the picture), then the picture's size.
    this.send(v, `M 0 0 ${width} ${height}`);
    this.send(v, `i ${JSON.stringify(this.about)}`);
    v.channel?.readyState === 'open' && v.channel.send(new Uint8Array([0x43, 0, 0, 0, 0, 0, 0, 0, 0]).buffer);
    this.sized(v, width, height);
    if (this.handedTo) this.send(v, `H ${this.handedTo}`);
    v.quality = { at: performance.now(), bytes: null, frames: null };
    this.ws?.send(JSON.stringify({ type: 'status', viewer: v.by }));
    this.on.state('watching');
    this.ticker.postMessage('start');
    this.sendWaiting();
  }

  /// What was written with nobody watching, sent now someone is.
  sendWaiting() {
    const v = this.viewer;
    if (!v?.in || !this.waiting.length) return;
    const gone = this.waiting.splice(0);
    for (const m of gone) this.send(v, `c ${JSON.stringify({ id: m.id, from: this.about.host, text: m.text, at: m.at })}`);
    this.on.sent?.(gone.map((m) => m.id));
  }

  sized(v, width, height) {
    v.sent = [width, height];
    this.send(v, `s ${width} ${height}`);
    this.send(v, `M 0 0 ${width} ${height}`);
  }

  line(v, l) {
    // Waiting beside the one watching: only Connect Anyway, or leaving.
    if (this.next === v && !v.in) {
      if (l === 'T 1') {
        v.take = true;
        this.decide(v);
      } else if (l === 'L 1' || l === 'L 2') this.gone(v);
      return;
    }
    if (l.startsWith('c ')) {
      const c = chatLine(l);
      if (!c) return;
      if (c.ack) return this.on.chatAck?.(c.ack);
      if (c.seen) return this.on.chatSeen?.(c.seen);
      if ('typing' in c) return this.on.typing?.(c.typing);
      // Acknowledged, and shown once: a viewer resends what wasn't
      // acknowledged when it's back.
      if (c.id) this.send(v, `c ${JSON.stringify({ ack: c.id })}`);
      if (c.id && this.chats.has(c.id)) return;
      if (c.id) this.chats.add(c.id);
      const id = c.id ?? `v${Date.now().toString(16)}${this.chats.size}`;
      this.on.chat({ id, from: v.by, text: c.text, at: Math.floor(Date.now() / 1000), mine: false });
    } else if (l.startsWith('u ')) {
      const [x, y] = l.slice(2).split(' ').map(Number);
      if (Number.isFinite(x) && Number.isFinite(y)) this.on.point({ x: Math.min(1, Math.max(0, x)), y: Math.min(1, Math.max(0, y)) });
    } else if (l.startsWith('D ')) {
      const d = drawLine(l);
      if (d && v.in) this.on.draw?.(d, v.by);
    } else if (l.startsWith('r ')) {
      const fps = Number(l.slice(2));
      if (fps > 0) this.track.applyConstraints({ frameRate: { max: fps } }).catch(() => {});
    } else if (l === 'L 1' || l === 'L 2') {
      this.gone(v);
    }
  }

  /// A help link of the same helper's for control (Periscope Help, or the
  /// Linux command), without a new code: { token, exe, command }.
  async handoff() {
    const r = await fetch('/api/agent/handoff', { method: 'POST', headers: { Authorization: `Bearer ${this.credentials}` } });
    if (!r.ok) throw new Error((await r.text().catch(() => '')) || String(r.status));
    return r.json();
  }

  /// An install link of the helper's for keeping Periscope Agent here, so
  /// they can help again ({ token, url }), asked for while it's still
  /// enrolled (the help page offers it once the session ends).
  async keepLink() {
    const r = await fetch('/api/agent/keep', { method: 'POST', headers: { Authorization: `Bearer ${this.credentials}` } });
    if (!r.ok) throw new Error((await r.text().catch(() => '')) || String(r.status));
    return r.json();
  }

  /// Periscope Help is on, as server device [device]: the viewer is told,
  /// so control is a Connect away for them (and any viewer after).
  handedOver(device) {
    this.handedTo = device;
    if (this.viewer?.in) this.send(this.viewer, `H ${device}`);
  }

  /// A message from the person to the viewer: sent now, or waiting until
  /// someone's watching. The message ({id, text, at, waiting}), or null
  /// for a blank one.
  say(text) {
    const t = text.trim().slice(0, 2000);
    if (!t || this.stopped) return null;
    const v = this.viewer;
    const id = `b${Date.now().toString(16)}${this.chats.size}`;
    this.chats.add(id);
    const m = { id, text: t, at: Math.floor(Date.now() / 1000), waiting: !v?.in };
    if (m.waiting) this.waiting.push(m);
    else this.send(v, `c ${JSON.stringify({ id, from: this.about.host, text: t, at: m.at })}`);
    return m;
  }

  /// The person was shown the viewer's message [id] (and all before it).
  seen(id) {
    if (this.viewer?.in) this.send(this.viewer, `c ${JSON.stringify({ seen: id })}`);
  }

  /// The person is typing, or stopped.
  typing(on) {
    if (this.viewer?.in) this.send(this.viewer, `c ${JSON.stringify({ typing: on })}`);
  }

  send(v, line) {
    if (v?.channel?.readyState === 'open') {
      try { v.channel.send(line); } catch { /* closing */ }
    }
  }

  /// Each tick: the connection's quality to the viewer every QUALITY_EVERY,
  /// and the picture's size if the browser changed it.
  async tick() {
    const v = this.viewer;
    if (!v?.in || !v.quality || performance.now() - v.quality.at < QUALITY_EVERY - 100) return;
    let stats;
    try { stats = await v.pc.getStats(); } catch { return; }
    let out = null, pair = null, remoteIn = null;
    const byId = new Map();
    stats.forEach((s) => {
      byId.set(s.id, s);
      if (s.type === 'outbound-rtp' && s.kind === 'video') out = s;
      if (s.type === 'remote-inbound-rtp' && s.kind === 'video') remoteIn = s;
      if (s.type === 'transport' && s.selectedCandidatePairId) pair = s.selectedCandidatePairId;
    });
    if (!pair) stats.forEach((s) => { if (s.type === 'candidate-pair' && s.nominated && s.state === 'succeeded') pair = s.id; });
    const now = performance.now();
    const secs = Math.max(0.001, (now - v.quality.at) / 1000);
    const bytes = out?.bytesSent ?? 0, frames = out?.framesEncoded ?? 0;
    const kbps = v.quality.bytes == null ? 0 : Math.round(((bytes - v.quality.bytes) * 8) / secs / 1000);
    const fps = v.quality.frames == null ? Math.round(out?.framesPerSecond ?? 0) : Math.round((frames - v.quality.frames) / secs);
    v.quality = { at: now, bytes, frames };
    const p = pair && byId.get(pair);
    const rtt = p?.currentRoundTripTime != null ? Math.round(p.currentRoundTripTime * 1000)
      : remoteIn?.roundTripTime != null ? Math.round(remoteIn.roundTripTime * 1000) : null;
    const loss = Math.round((remoteIn?.fractionLost ?? 0) * 1000);
    const remote = p && byId.get(p.remoteCandidateId);
    const local = p && byId.get(p.localCandidateId);
    const at = remote ? `${remote.address ?? remote.ip} ${remote.port}` : '';
    const path = v.relays.has(at) ? 'relay' : local?.candidateType === 'host' && remote?.candidateType === 'host' ? 'lan' : 'internet';
    this.send(v, qualityLine({ rtt, loss, kbps, fps, path }));
    // The size the browser encodes at, as the viewer's told it.
    const w = out?.frameWidth, h = out?.frameHeight;
    if (w && h && (w !== v.sent?.[0] || h !== v.sent?.[1])) this.sized(v, w, h);
  }

  /// A viewer gone (left, dropped, or replaced): remembered, so the same
  /// one back soon comes straight in.
  gone(v, quietly = false) {
    if (v.closed) return;
    v.closed = true;
    v.answer?.(false);
    v.sender?.replaceTrack(null).catch(() => { /* closing */ });
    if (v.in) this.last = { fp: fingerprintOf(v.offer), by: v.by, at: Date.now() };
    if (v.in) this.on.drawGone?.(v.by);
    clearTimeout(v.waitTimer);
    try { v.pc.close(); } catch { /* closed */ }
    if (this.next === v) this.next = null;
    if (this.viewer === v) {
      this.viewer = null;
      if (!quietly || v.in) this.ws?.readyState === WebSocket.OPEN && this.ws.send(JSON.stringify({ type: 'status', viewer: null }));
      if (!this.stopped) this.on.state('waiting');
    }
  }

  /// The person stops: the viewer's told, the help session ends now (not
  /// ten minutes later), and nothing is shared any more.
  async stop() {
    if (this.stopped) return;
    const v = this.viewer;
    if (v) this.send(v, 'e ended');
    if (this.next) this.send(this.next, 'e ended');
    this.end('ended-here');
    try {
      await fetch('/api/agent', { method: 'DELETE', headers: { Authorization: `Bearer ${this.credentials}` } });
    } catch { /* the server ends it in ten minutes */ }
  }

  /// Let go without having started (enrolling failed).
  dispose() {
    this.stopped = true;
    this.ticker.terminate();
  }

  end(state) {
    this.stopped = true;
    this.asking?.answer?.(false);
    this.asking = null;
    const v = this.viewer;
    if (v) setTimeout(() => this.gone(v, true), 200);
    const n = this.next;
    if (n) setTimeout(() => this.gone(n, true), 200);
    this.ws?.close();
    this.ticker.terminate();
    for (const t of this.stream.getTracks()) t.stop();
    try { sessionStorage.removeItem(keyFor(this.token)); } catch { /* none kept */ }
    this.on.state(state);
  }
}
