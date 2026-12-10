<!-- Waking a saved host or an agent computer, as the app does
     (lib/features/wake/wake_dialog.dart), signing in to its router first if
     it's woken through one (its Wake Through, or the Wake Router the server
     picks for its network), then waiting with the app's beacon until it's up
     (the host's service answers, or the computer's agent is back online),
     resending every 15 seconds, for up to two minutes. Mode 'wake' (a plain
     Wake) says it's awake and offers Connect; mode 'connect' asks "Wake and
     Connect?" first ([ask] false skips the question, when a Wake and Connect
     button already asked it) and connects once it's up. For a computer,
     [path] is its wake (`/devices/{id}/wake`), and it counts as on once its agent is online
     (deviceUp). onDone(result): 'connect' (it's up and Connect was pressed),
     'awake' (up, closed), 'waiting' (closed while still waiting: the page
     watches on), 'closed' (after it didn't answer or couldn't be sent);
     'up' or 'anyway' (connect mode: connect now), or 'cancel'. -->
<script>
  import { onDestroy } from 'svelte';
  import { api } from './api.js';
  import { t, andList } from './i18n.js';
  import Modal from './Modal.svelte';
  import Icon from './Icon.svelte';
  import { fadeIn, fadeOut } from './motion.js';
  import SshSignIn from './SshSignIn.svelte';
  import ProbeDialog from './ProbeDialog.svelte';
  import { toast } from './toast.svelte.js';
  import { appearance } from './appearance.svelte.js';
  import { typed, wakeVia, sendWake, isUp, deviceUp, routerOf, wakeAnswer } from './wake.js';

  let { host, hosts = null, mode = 'wake', ask = true, path = null, onDone } = $props();

  const POLL = 2000;
  const RESEND = 15000;
  const TIMEOUT = 120000;

  // svelte-ignore state_referenced_locally
  const wakePath = path ?? `/hosts/${host.id}/wake`;
  // A computer is up once its agent is back online; a host, once its service answers.
  // svelte-ignore state_referenced_locally
  const answers = path ? (h) => deviceUp(h.id) : isUp;

  let step = $state(null); // 'confirm' | 'login' | 'wait'
  let via = $state(null);
  let login = $state(null);
  // The wait: sending, waiting, up, timedout or failed.
  let phase = $state('sending');
  let elapsed = $state(0);
  let sent = $state(0);
  let failure = $state('');
  // Whether a wake went straight to its address (the server says `unicast`),
  // which only works while the last router remembers it; and where the last
  // one went, for the line under the body.
  let caveat = $state(false);
  let where = $state('');
  // This wait's own lines, for Details: what the server answered each wake,
  // and the lines its log has for it.
  let details = $state([]);
  let showDetails = $state(false);
  let started = 0;
  let run = 0;
  let finished = false;

  const protocols = { ssh: 'SSH', rdp: 'RDP', vnc: 'VNC' };
  const clock = (ms) => `${Math.floor(ms / 60000)}:${String(Math.floor(ms / 1000) % 60).padStart(2, '0')}`;

  function done(result, answer) {
    if (finished) return;
    finished = true;
    run++;
    onDone?.(result, answer);
  }

  async function begin() {
    // A computer has no Wake Through: the server says when a router's needed.
    if (!path) {
      const list = hosts ?? (await api('GET', '/hosts').catch(() => ({ hosts: [] }))).hosts;
      via = wakeVia(host, list);
      if (host.options?.wake_via && !via) {
        toast(t('wakeFlowViaGone', { host: host.label }), { error: true });
        done('cancel');
        return;
      }
    }
    // Asks first only with Confirm Before Waking on, as the app does.
    if (ask && appearance.confirmWake) step = 'confirm';
    else next();
  }
  begin();

  // After the question: the router's sign-in if it's needed, else the wake.
  function next() {
    if (via && !typed[via.client]) {
      openLogin();
      return;
    }
    wait(false);
  }

  function openLogin(hostKey = null) {
    const saved = via ? typed[via.client] : null;
    login = { username: saved?.username || via?.username || '', method: saved?.key ? 'key' : 'password', password: saved?.password ?? '', key: saved?.key ?? '', passphrase: saved?.passphrase ?? '', ask: hostKey, error: '', busy: false };
    step = 'login';
  }

  // The server asked for a router's sign-in: the router it named is the one to
  // sign in to (a Wake Router it picked, where none was known here). True if
  // that's a router whose sign-in was typed already, to send with at once.
  let retried = false;
  function heard(r) {
    const named = routerOf(r);
    if (named && via?.client !== named.client) via = named;
    if (r.ask === 'login' && via && typed[via.client] && !retried) {
      retried = true;
      return true;
    }
    if (r.ask === 'hostkey') openLogin(r);
    else openLogin();
    return false;
  }

  async function submitLogin(trust = null) {
    const l = login;
    l.busy = true;
    l.error = '';
    // Answered: a new question, if one comes, is asked afresh.
    l.ask = null;
    const creds = { username: l.username, password: l.method === 'password' ? l.password : '', key: l.method === 'key' ? l.key : '', passphrase: l.method === 'key' ? l.passphrase : '' };
    try {
      const r = await sendWake(wakePath, via, { creds, trust });
      l.busy = false;
      if (r.log?.length && r.ask) {
        started = Date.now();
        details = [];
        note(`wake not sent: ${wakeAnswer(r)}`, r.log);
      }
      if (r.ask === 'hostkey') {
        l.ask = r;
        return;
      }
      if (r.ask) {
        l.error = t('wakeFlowSignInToWake');
        return;
      }
      // That was the first wake.
      wait(true, r);
    } catch (e) {
      l.busy = false;
      l.error = e.message;
      // What the server did with it, for Details under the sign-in.
      started = Date.now();
      details = [];
      note(`wake not sent: ${e.message}`, e.data?.log);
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
    caveat = false;
    where = '';
    details = [];
    const start = Date.now();
    started = start;
    let lastSend = start;
    const live = () => mine === run;
    const tick = setInterval(() => { if (live()) elapsed = Date.now() - start; }, 500);
    try {
      let r = first;
      if (!alreadySent) {
        try {
          r = await sendWake(wakePath, via);
        } catch (e) {
          if (!live()) return;
          note(`wake 1 not sent: ${e.message}`, e.data?.log);
          // It may have come on by itself meanwhile (a computer whose agent
          // connected a moment ago is "already on"): then it's awake, not a
          // wake that failed.
          if (await answers(host)) {
            if (!live()) return;
            note('it is already up');
            awake();
            return;
          }
          if (!live()) return;
          phase = 'failed';
          failure = e.message;
          return;
        }
        if (!live()) return;
        if (r.ask) {
          step = null;
          if (heard(r)) wait(false);
          return;
        }
      }
      sent = 1;
      heardFrom(r);
      note(`wake 1 sent: ${wakeAnswer(r)}`, r?.log);
      phase = 'waiting';
      while (live() && Date.now() - start < TIMEOUT) {
        await new Promise((ok) => setTimeout(ok, POLL));
        if (!live()) return;
        if (await answers(host)) {
          if (!live()) return;
          note(`up after ${Math.round((Date.now() - start) / 1000)} s`);
          awake();
          return;
        }
        if (Date.now() - lastSend >= RESEND) {
          lastSend = Date.now();
          try {
            const again = await sendWake(wakePath, via, { again: true });
            if (!again.ask) {
              sent++;
              heardFrom(again);
              note(`wake ${sent} sent: ${wakeAnswer(again)}`, again.log);
            } else {
              note(`resend not sent: ${wakeAnswer(again)}`, again.log);
            }
          } catch (e) {
            // Still waiting: the next resend may get through.
            note(`resend not sent: ${e.message}`, e.data?.log);
          }
        }
      }
      if (live()) {
        note(`no answer after ${Math.round((Date.now() - start) / 1000)} s, ${sent === 1 ? '1 wake' : `${sent} wakes`} sent`);
        phase = 'timedout';
      }
    } finally {
      clearInterval(tick);
      if (live()) elapsed = Date.now() - start;
    }
  }

  // Check From the Network, for a computer that didn't answer.
  let probing = $state(null);
  async function checkFromNetwork() {
    try {
      const device = await api('GET', `/devices/${host.id}`);
      // One with no IPv4 address reported has nothing to check (the app's
      // dialog does the same).
      const address = device.wake?.address;
      if (address) probing = { device, address };
    } catch (e) {
      toast(e.message, { error: true });
    }
  }

  // It's up: a beat so "awake" registers before the session replaces it.
  function awake() {
    const mine = run;
    phase = 'up';
    if (mode === 'connect') setTimeout(() => { if (mine === run) done('up'); }, 450);
  }

  // A line for Details, with the time into the wait, then the server's own
  // lines for that wake.
  function note(text, log = []) {
    details.push(`${clock(Date.now() - started)} ${text}`);
    for (const line of log ?? []) details.push(line);
  }

  async function copyDetails() {
    try {
      await navigator.clipboard.writeText(details.join('\n') + '\n');
      toast(t('wakeDetailsCopied'));
    } catch {
      toast(t('wakeFlowCopyFailed'), { error: true });
    }
  }

  // What an answer says about the wake: straight to its address (the
  // server's `unicast`), through a router, or through computers on its
  // network, by name (the app's wakeThrough; the router's interfaces stay in
  // Details).
  function heardFrom(r) {
    caveat = caveat || r?.unicast === true;
    const names = r?.via ? [r.via] : (r?.through ?? []);
    where = names.length ? t('wakeSentThrough', { names: andList(names) }) : '';
  }

  // Closing a plain Wake: while it still waits, the page watches on.
  function close() {
    if (mode === 'connect') done('cancel');
    else done(phase === 'up' ? 'awake' : phase === 'sending' || phase === 'waiting' ? 'waiting' : 'closed');
  }

  onDestroy(() => { run++; });

  const color = $derived(phase === 'up' ? 'var(--online)' : phase === 'timedout' || phase === 'failed' ? 'var(--danger)' : 'var(--asleep)');
  const active = $derived(phase === 'sending' || phase === 'waiting');
  const title = $derived(
    phase === 'up' ? t('wakeAwakeTitle', { host: host.label })
    : phase === 'timedout' ? t('wakeTimedOutTitle', { host: host.label })
    : phase === 'failed' ? t('wakeFailedTitle')
    : t('wakeTitle', { host: host.label }),
  );
  const body = $derived(
    phase === 'sending' ? t('wakeSending')
    : phase === 'waiting'
      ? path
        ? t('wakeWaitingComputer', { host: host.label, count: sent, elapsed: clock(elapsed) })
        : t('wakeWaiting', { protocol: protocols[host.protocol] ?? host.protocol, port: host.port, count: sent, elapsed: clock(elapsed) })
    : phase === 'up' ? (mode === 'connect' ? t('wakeAwakeBody') : t('wakeReadyBody'))
    : phase === 'timedout'
      ? path
        ? caveat ? t('wakeTimedOutArpComputer') : t('wakeTimedOutFirmwareComputer')
        : caveat ? t('wakeTimedOutArp') : t('wakeTimedOutFirmware')
      : failure,
  );
  const glyph = $derived(phase === 'up' ? 'check-circle' : phase === 'timedout' || phase === 'failed' ? 'warning-circle' : 'lightning');
</script>

<!-- This wake's own lines, behind Details (the app's waking dialog has the same). -->
{#snippet detailsBlock()}
  <div class="details-block">
    <button class="button text details-toggle" type="button" aria-expanded={showDetails} onclick={() => (showDetails = !showDetails)}>
      {showDetails ? t('wakeHideDetails') : t('wakeDetails')}<span class="chev" class:open={showDetails}><Icon name="caret-down" size={18} /></span>
    </button>
    {#if showDetails}
      <!-- Focusable so it scrolls from the keyboard. -->
      <!-- svelte-ignore a11y_no_noninteractive_tabindex -->
      <pre class="details" tabindex="0" aria-label={t('wakeDetails')}>{details.join('\n')}</pre>
      <button class="button text copy" type="button" onclick={copyDetails}><Icon name="copy" size={16} />{t('wakeDetailsCopy')}</button>
    {/if}
  </div>
{/snippet}

{#if step === 'confirm'}
  <Modal title={mode === 'connect' ? t('hostsWakeAndConnectTitle') : t('hostsWakeTitle')} onClose={() => done('cancel')}>
    {#snippet children()}
      <p class="muted">{mode === 'connect' ? t('hostsWakeAndConnectBody', { host: host.label }) : t('hostsWakeBody', { host: host.label })}</p>
    {/snippet}
    {#snippet footer()}
      <button class="button text" type="button" onclick={() => done('cancel')}>{t('commonCancel')}</button>
      <button class="button primary" type="button" onclick={() => { step = null; next(); }}><Icon name="lightning" size={16} />{mode === 'connect' ? t('hostsWakeAndConnect') : t('commonWake')}</button>
    {/snippet}
  </Modal>
{:else if step === 'login'}
  <Modal title={t('wakeFlowLoginTitle', { host: host.label })} onClose={() => done('cancel')}>
    {#snippet children(close)}
      <SshSignIn plain idPrefix="wf" bind:username={login.username} bind:method={login.method} bind:password={login.password}
        bind:key={login.key} bind:passphrase={login.passphrase} ask={login.ask} error={login.error} busy={login.busy}
        submitLabel={login.busy ? t('statusWaking') : t('commonWake')} trustLabel={t('wakeFlowTrustAndWake')}
        note={t('wakeFlowLoginNote', { router: via.label })}
        onSubmit={() => submitLogin()} onTrust={(fp) => submitLogin(fp)} onDistrust={() => (login.ask = null)} onCancel={close} />
      {#if details.length}{@render detailsBlock()}{/if}
    {/snippet}
  </Modal>
{:else if step === 'wait'}
  <Modal title="" onClose={close} closeX={false}>
    {#snippet children()}
      <div class="wake" style:--beacon={color}>
        <div class="beacon" class:active aria-hidden="true">
          <span class="core"></span>
          {#if active}<span class="ring"></span><span class="ring r2"></span><span class="ring r3"></span>{:else}<span class="still"></span>{/if}
          <!-- The moment it answers: one ring goes out, as the app's beacon. -->
          {#if phase === 'up'}<span class="burst"></span>{/if}
          <!-- The bolt giving way to the check or the warning: a cross-fade
               (move: in on ease, out on exit), as the app's switcher. -->
          <span class="glyph">{#key glyph}<span in:fadeIn out:fadeOut><Icon name={glyph} size={36} /></span>{/key}</span>
        </div>
        <h3>{title}</h3>
        <p class="muted" aria-live="polite">{body}</p>
        {#if phase === 'waiting' && where}<p class="where">{where}</p>{/if}
        <!-- A computer that didn't answer: something on its network can tell
             asleep or off from on with its agent not connected, at the
             address it's woken at (its page has the same check). -->
        {#if phase === 'timedout' && path}
          <button class="button text check" type="button" onclick={checkFromNetwork}><Icon name="speedometer" size={16} />{t('probeAction')}</button>
        {/if}
        {#if probing}<ProbeDialog device={probing.device} address={probing.address} onClose={() => (probing = null)} />{/if}
        {#if details.length}{@render detailsBlock()}{/if}
      </div>
    {/snippet}
    {#snippet footer()}
      <div class="actions">
        {#if mode === 'connect'}
          <button class="button text" type="button" onclick={() => done('cancel')}>{t('commonCancel')}</button>
          {#if phase === 'timedout'}<button class="button" type="button" onclick={() => wait(false)}>{t('wakeKeepTrying')}</button>{/if}
          {#if phase === 'failed'}<button class="button" type="button" onclick={() => wait(false)}>{t('commonTryAgain')}</button>{/if}
          {#if phase !== 'up'}<button class="button primary" type="button" onclick={() => done('anyway')}>{t('wakeConnectAnyway')}</button>{/if}
        {:else}
          <button class="button text" type="button" onclick={close}>{t('commonClose')}</button>
          {#if phase === 'up'}<button class="button primary" type="button" onclick={() => done('connect')}>{t('commonConnect')}</button>{/if}
          {#if phase === 'timedout'}<button class="button primary" type="button" onclick={() => wait(false)}>{t('wakeKeepTrying')}</button>{/if}
          {#if phase === 'failed'}<button class="button primary" type="button" onclick={() => wait(false)}>{t('commonTryAgain')}</button>{/if}
        {/if}
      </div>
    {/snippet}
  </Modal>
{/if}

<style>
  .wake { display: flex; flex-direction: column; align-items: center; text-align: center; max-width: 380px; margin: -12px auto 0; }
  .wake h3 { margin: var(--s4) 0 var(--s2); font-size: var(--fs-name); text-wrap: balance; }
  .wake p { margin: 0; font-size: var(--fs-body); line-height: 1.5; }
  .wake .where { margin-top: var(--s3); font-size: var(--fs-meta); color: var(--text-3); overflow-wrap: anywhere; }
  .beacon { position: relative; width: 120px; height: 120px; color: var(--beacon); }
  .beacon > span { position: absolute; left: 50%; top: 50%; border-radius: 50%; transform: translate(-50%, -50%); }
  .core { width: 60px; height: 60px; background: color-mix(in srgb, var(--beacon) 14%, transparent); }
  .still { width: 60px; height: 60px; border: 1.5px solid color-mix(in srgb, var(--beacon) 60%, transparent); }
  /* As the app's beacon: each ring grows on ease-out while it fades on a
     straight line, a third of the way apart. */
  .ring { width: 60px; height: 60px; border: 1.5px solid var(--beacon); opacity: 0;
    animation: ping-grow 1.8s cubic-bezier(0, 0, 0.58, 1) infinite, ping-fade 1.8s linear infinite; }
  .r2 { animation-delay: -0.6s; }
  .r3 { animation-delay: -1.2s; }
  .glyph { display: inline-grid; }
  .glyph > span { grid-area: 1 / 1; display: inline-flex; }
  @keyframes ping-grow { from { width: 60px; height: 60px; } to { width: 120px; height: 120px; } }
  @keyframes ping-fade { from { opacity: 0.55; } to { opacity: 0; } }
  /* The answer: one ring out over the ping token, growing on ease-out, its
     light and line thinning on a straight line, as the app's. */
  .burst { width: 60px; height: 60px; border: 3.5px solid var(--beacon); opacity: 0;
    animation: burst-grow var(--ping) cubic-bezier(0, 0, 0.58, 1) 1, burst-fade var(--ping) linear 1; }
  @keyframes burst-grow { from { width: 60px; height: 60px; } to { width: 120px; height: 120px; } }
  @keyframes burst-fade { from { opacity: 0.7; border-width: 3.5px; } to { opacity: 0; border-width: 1px; } }
  @media (prefers-reduced-motion: reduce) {
    .ring { animation: none; opacity: 0.3; }
    .r2, .r3, .burst { display: none; }
  }
  /* Settings' Reduce Motion: the same still ring, not none at all. */
  :global([data-calm]) .ring { opacity: 0.3; }
  :global([data-calm]) :is(.r2, .r3), :global([data-calm]) .burst { display: none; }
  .actions { display: flex; justify-content: center; gap: var(--s2); flex-wrap: wrap; width: 100%; }
  .details-block { display: flex; flex-direction: column; align-items: center; align-self: stretch; text-align: center; }
  .details-toggle { margin-top: var(--s3); height: 36px; font-size: var(--fs-meta); }
  .chev { display: inline-flex; transition: transform var(--quick) var(--ease); }
  .chev.open { transform: rotate(180deg); }
  .details { align-self: stretch; margin: var(--s1) 0 0; max-height: 200px; overflow: auto; padding: 10px var(--s3); text-align: left;
    border: 1px solid var(--border); border-radius: var(--r-md); background: var(--raised); color: var(--text-2);
    font-family: var(--mono); font-size: var(--fs-caption); line-height: 1.5; white-space: pre-wrap; overflow-wrap: anywhere; }
  .details:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .copy { height: 32px; font-size: var(--fs-meta); }
  .check { margin-top: var(--s3); height: 36px; font-size: var(--fs-meta); }
</style>
