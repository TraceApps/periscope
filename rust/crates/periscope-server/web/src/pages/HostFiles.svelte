<!-- A saved SSH host's files with no terminal (or a remote desktop host's,
     over SSH on the same machine), as the app's Browse Files:
     signs in the way the terminal does (the same card, host key and sign-in
     questions, the same connecting page with Cancel, the same words when
     the host can't be reached or the session ends), then browses, downloads
     and sends files over SFTP. The server
     holds the connection only while this page is open (and ends it after half
     an hour with nothing asked of it). -->
<script>
  import { api } from '../lib/api.js';
  import { t } from '../lib/i18n.js';
  import Icon from '../lib/Icon.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import SessionState from '../lib/SessionState.svelte';
  import { describeNetworkError } from '../lib/net-errors.js';
  import { overSsh } from '../lib/kinds.js';
  import { secondPassword } from '../lib/second-password.js';
  import FileBrowser from '../lib/FileBrowser.svelte';
  import SshSignIn from '../lib/SshSignIn.svelte';
  import SshPrompts from '../lib/SshPrompts.svelte';
  import WakeFlow from '../lib/WakeFlow.svelte';

  let { id, onBack, onTerminal, backLabel = t('navHosts') } = $props();
  let host = $state(null);
  // form, connecting, prompts, files, failed (never reached it) or ended.
  let stage = $state('form');
  // A failure's own words (the server's), behind Details.
  let technical = $state('');
  const endpoint = $derived(host ? `${host.username ? `${host.username}@` : ''}${host.address}${host.protocol === 'ssh' && host.port !== 22 ? `:${host.port}` : ''}` : '');
  let username = $state('');
  let method = $state('password');
  let password = $state('');
  let key = $state('');
  let passphrase = $state('');
  let error = $state('');
  let ask = $state(null);
  let prompts = $state(null);
  let answers = $state([]);
  let session = $state('');
  let waking = $state(false);
  let socket = null;
  // What signed in, in this page's memory only, for Reconnect.
  let kept = null;
  const second = secondPassword();

  $effect(() => {
    let gone = false;
    api('GET', `/hosts/${id}`)
      .then((r) => {
        if (gone) return;
        host = r;
        username = r.username;
        document.title = `${r.label} · ${t('navFiles')}`;
      })
      .catch((e) => { if (!gone) error = e.message; });
    return () => { gone = true; close(); };
  });

  function close() {
    const s = socket;
    socket = null;
    session = '';
    try { s?.close(); } catch {}
  }

  function connect(trust) {
    close();
    error = '';
    technical = '';
    ask = null;
    prompts = null;
    stage = 'connecting';
    const proto = location.protocol === 'https:' ? 'wss' : 'ws';
    second.start();
    const mine = new WebSocket(`${proto}://${location.host}/api/hosts/${id}/files`);
    socket = mine;
    mine.onopen = () => {
      mine.send(JSON.stringify({
        username, password: method === 'password' ? password : '', key: method === 'key' ? key : '',
        passphrase: method === 'key' ? passphrase : '', trust: trust ?? null,
      }));
    };
    mine.onmessage = (e) => {
      if (mine !== socket || typeof e.data !== 'string') return;
      const m = JSON.parse(e.data);
      if (m.type === 'ready') {
        kept = { username, method, password, key, passphrase };
        second.signedIn();
        // Signed in: what was typed is gone from the page's fields.
        password = '';
        key = '';
        passphrase = '';
        session = m.session;
        stage = 'files';
      } else if (m.type === 'prompts') {
        // The password a key-then-password host wants, typed once in this
        // tab: given again without asking (second-password.js).
        const again = second.answerFor(m);
        if (again) { mine.send(JSON.stringify({ type: 'answers', answers: again })); return; }
        prompts = m;
        answers = m.prompts.map(() => '');
        stage = 'prompts';
      } else if (m.type === 'hostkey') {
        ask = m;
        stage = 'form';
      } else if (m.type === 'error') {
        // Not reached: in plain words with the server's own behind Details,
        // on the page that says so, as the terminal's. Refused: the
        // sign-in, to change what was typed.
        const plain = m.network ? describeNetworkError(m.error, host?.address ?? '', overSsh(host) ? host.port : 22) : null;
        error = plain ?? m.error;
        technical = plain ? m.error : '';
        stage = m.network ? 'failed' : 'form';
      } else if (m.type === 'closed') {
        error = m.error ?? '';
        session = '';
        stage = 'ended';
      }
    };
    mine.onclose = () => {
      if (mine !== socket) return;
      socket = null;
      session = '';
      if (stage === 'files') { stage = 'ended'; error ||= t('sessionConnectionLost'); }
      else if (stage === 'connecting' || stage === 'prompts') { prompts = null; stage = 'failed'; error ||= t('sessionClosedByServer'); }
    };
  }

  function answer() {
    if (socket?.readyState !== 1) return;
    second.typed(prompts, answers);
    socket.send(JSON.stringify({ type: 'answers', answers }));
    prompts = null;
    stage = 'connecting';
  }

  // Cancel, while it connects or asks: back to the sign-in.
  function cancelPrompts() {
    try { socket?.send(JSON.stringify({ type: 'answers', answers: null })); } catch {}
    prompts = null;
    stage = 'form';
    close();
  }

  // From the ended session: with what was typed, else the form.
  function again() {
    if (kept) {
      ({ username, method, password, key, passphrase } = kept);
      connect(null);
    } else stage = 'form';
  }
</script>

<header class="head">
  <button class="link tall-hit" type="button" onclick={onBack}>&larr; {backLabel}</button>
  <!-- The app's title: "Files on {host}". -->
  <h1>{host ? t('filesTitle', { host: host.label }) : t('navFiles')}</h1>
  {#if host && stage === 'files'}
    <span class="end">
      {#if host.protocol === 'ssh'}<button class="button small" type="button" onclick={() => onTerminal(host)}><Icon name="terminal" size={16} />{t('hostCardOpenTerminal')}</button>{/if}
      <button class="button small" type="button" onclick={() => { close(); stage = 'ended'; error = ''; }}>{t('commonDisconnect')}</button>
    </span>
  {/if}
</header>

{#if host && (stage === 'form' || stage === 'prompts')}
  <!-- An SSH or SFTP host's files come over its own port; a remote desktop
       host's over SSH on port 22 of the same machine. -->
  <p class="where muted">{host.username ? `${host.username}@` : ''}{host.address}{overSsh(host) && host.port !== 22 ? `:${host.port}` : ''}{overSsh(host) ? '' : ' · SSH'}</p>
{/if}
{#if !host}
  {#if error}<p class="error" role="alert">{error}</p>{:else}<Spinner />{/if}
{:else if stage === 'form'}
  <SshSignIn bind:username bind:method bind:password bind:key bind:passphrase {ask} {error} idPrefix="f-{id}"
    note={t('filesSignInNote')}
    onSubmit={() => { second.forget(); connect(null); }} onTrust={(fp) => connect(fp)} onDistrust={() => (ask = null)}>
    {#snippet extra()}
      {#if error && host.mine && host.options?.mac}<button class="button" type="button" onclick={() => (waking = true)}><Icon name="lightning" size={16} />{t('hostsWakeAndConnect')}</button>{/if}
    {/snippet}
  </SshSignIn>
{:else if stage === 'prompts' && prompts}
  <SshPrompts {prompts} bind:answers title={t('sshSignInTo', { host: host.label })} idPrefix="f-q-{id}" onAnswer={answer} onCancel={cancelPrompts} />
{:else if stage === 'connecting'}
  <SessionState inline kind="connecting" name={host.label} {endpoint} status={t('filesConnecting')} onCancel={cancelPrompts} />
{:else if stage === 'files' && session}
  {#key session}
    <FileBrowser id={0} name={host.label} base={`/terminal/${session}/files`} openNow page />
  {/key}
{:else if stage === 'ended' || stage === 'failed'}
  <!-- The terminal's page for the same moments: what happened (Details
       behind it), the way back first, Try Again or Reconnect, Wake and
       Connect when it can be woken, and Change Sign-In. -->
  <SessionState inline kind={stage} name={host.label} detail={error || t('filesDisconnected')} {technical}
    onRetry={stage === 'failed' ? () => connect(null) : again}
    onWake={stage === 'failed' && host.mine && host.options?.mac ? () => { stage = 'form'; waking = true; } : null}
    {onBack} {backLabel}
    onEdit={() => { error = ''; stage = 'form'; }} editLabel={t('sessionChangeSignIn')} />
{/if}

{#if waking}
  <WakeFlow {host} mode="connect" ask={false} onDone={(r) => { waking = false; if (r === 'up' || r === 'anyway') connect(null); }} />
{/if}

<style>
  .head { display: flex; align-items: baseline; gap: 10px 14px; flex-wrap: wrap; margin-bottom: var(--s3); }
  h1 { margin: 0; font-size: var(--fs-title); overflow-wrap: anywhere; }
  .link { background: none; border: 0; color: var(--accent); font: inherit; cursor: pointer; padding: 0; }
  .end { display: flex; gap: var(--s2); flex-wrap: wrap; margin-left: auto; }
  .where { margin: 0 0 var(--s3); font-size: var(--fs-body); }
</style>
