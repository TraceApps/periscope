<!-- A saved SSH host's files with no terminal (or a remote desktop host's,
     over SSH on the same machine), as the app's Browse Files:
     signs in the way the terminal does (the same card, host key and sign-in
     questions), then browses, downloads and sends files over SFTP. The server
     holds the connection only while this page is open (and ends it after half
     an hour with nothing asked of it). -->
<script>
  import { api } from '../lib/api.js';
  import Icon from '../lib/Icon.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import FileBrowser from '../lib/FileBrowser.svelte';
  import SshSignIn from '../lib/SshSignIn.svelte';
  import SshPrompts from '../lib/SshPrompts.svelte';
  import WakeFlow from '../lib/WakeFlow.svelte';

  let { id, onBack, onTerminal, backLabel = 'Computers' } = $props();
  let host = $state(null);
  // form, connecting, prompts, files or ended.
  let stage = $state('form');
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

  $effect(() => {
    let gone = false;
    api('GET', `/hosts/${id}`)
      .then((r) => {
        if (gone) return;
        host = r;
        username = r.username;
        document.title = `${r.label} · Files`;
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
    ask = null;
    prompts = null;
    stage = 'connecting';
    const proto = location.protocol === 'https:' ? 'wss' : 'ws';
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
        // Signed in: what was typed is gone from the page's fields.
        password = '';
        key = '';
        passphrase = '';
        session = m.session;
        stage = 'files';
      } else if (m.type === 'prompts') {
        prompts = m;
        answers = m.prompts.map(() => '');
        stage = 'prompts';
      } else if (m.type === 'hostkey') {
        ask = m;
        stage = 'form';
      } else if (m.type === 'error') {
        error = m.error;
        stage = 'form';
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
      if (stage === 'files') { stage = 'ended'; error ||= 'The connection was lost.'; }
      else if (stage === 'connecting' || stage === 'prompts') { prompts = null; stage = 'form'; error ||= 'The connection closed.'; }
    };
  }

  function answer() {
    if (socket?.readyState !== 1) return;
    socket.send(JSON.stringify({ type: 'answers', answers }));
    prompts = null;
    stage = 'connecting';
  }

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
  <button class="link" type="button" onclick={onBack}>&larr; {backLabel}</button>
  <h1>{host?.label ?? 'Files'}</h1>
  {#if host && stage === 'files'}
    <span class="end">
      {#if host.protocol === 'ssh'}<button class="button small" type="button" onclick={() => onTerminal(host)}><Icon name="terminal" size={16} />Open Terminal</button>{/if}
      <button class="button small" type="button" onclick={() => { close(); stage = 'ended'; error = ''; }}>Disconnect</button>
    </span>
  {/if}
</header>

{#if host && stage !== 'files'}
  <!-- A remote desktop host's files come over SSH on port 22 of the same machine. -->
  <p class="where muted">{host.username ? `${host.username}@` : ''}{host.address}{host.protocol === 'ssh' && host.port !== 22 ? `:${host.port}` : ''}{host.protocol !== 'ssh' ? ' · SSH' : ''}</p>
{/if}
{#if !host}
  {#if error}<p class="error" role="alert">{error}</p>{:else}<Spinner />{/if}
{:else if stage === 'form'}
  <SshSignIn bind:username bind:method bind:password bind:key bind:passphrase {ask} {error} idPrefix="f-{id}"
    note="Nothing you type here is saved. It goes to the server only to sign in, and the server keeps the connection only while this page is open."
    onSubmit={() => connect(null)} onTrust={(fp) => connect(fp)} onDistrust={() => (ask = null)}>
    {#snippet extra()}
      {#if error && host.mine && host.options?.mac}<button class="button" type="button" onclick={() => (waking = true)}><Icon name="lightning" size={16} />Wake and Connect</button>{/if}
    {/snippet}
  </SshSignIn>
{:else if stage === 'prompts' && prompts}
  <SshPrompts {prompts} bind:answers title={`Sign In to ${host.label}`} idPrefix="f-q-{id}" onAnswer={answer} onCancel={cancelPrompts} />
{:else if stage === 'connecting'}
  <Spinner label="Connecting…" />
{:else if stage === 'files' && session}
  {#key session}
    <FileBrowser id={0} name={host.label} base={`/terminal/${session}/files`} openNow />
  {/key}
{:else if stage === 'ended'}
  <p class:error={!!error} role={error ? 'alert' : undefined}>{error || 'Disconnected.'}</p>
  <div class="row"><button class="button primary" type="button" onclick={again}>Reconnect</button></div>
{/if}

{#if waking}
  <WakeFlow {host} mode="connect" ask={false} onDone={(r) => { waking = false; if (r === 'up' || r === 'anyway') connect(null); }} />
{/if}

<style>
  .head { display: flex; align-items: baseline; gap: 10px 14px; flex-wrap: wrap; margin-bottom: 12px; }
  h1 { margin: 0; font-size: 22px; overflow-wrap: anywhere; }
  .link { background: none; border: 0; color: var(--accent); font: inherit; cursor: pointer; padding: 0; }
  .end { display: flex; gap: 8px; flex-wrap: wrap; margin-left: auto; }
  .where { margin: 0 0 12px; font-size: 14px; }
  .row { display: flex; gap: 8px; flex-wrap: wrap; }
  .button.small { height: 34px; padding: 0 14px; font-size: 14px; white-space: nowrap; }
</style>
