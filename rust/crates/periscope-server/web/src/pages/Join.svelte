<!-- An install link, opened on the computer being added: anyone with the
     link sees it, no sign-in. -->
<script>
  import { api } from '../lib/api.js';
  import Copy from '../lib/Copy.svelte';
  import Icon from '../lib/Icon.svelte';
  import { until } from '../lib/time.js';
  import Logo from '../lib/Logo.svelte';
  import { server } from '../lib/server.svelte.js';

  let { token } = $props();
  let info = $state(null);
  let error = $state('');

  $effect(() => {
    api('GET', `/join/${encodeURIComponent(token)}`)
      .then((i) => (info = i))
      .catch((e) => (error = e.status === 404 ? 'missing' : e.message));
  });

  const base = location.origin;
  const url = $derived(`${base}/join/${token}`);
  const command = $derived(`curl -fsSL ${url}/install.sh | sh`);
  const ua = navigator.userAgent;
  const linux = /Linux|X11|CrOS/.test(ua) && !/Android/.test(ua);
  const arm = /aarch64|arm64/i.test(ua);
  const expires = $derived(info?.expires ? until(info.expires) : '');
</script>

<main>
  <div class="brand">
    <Logo size={36} /><span>Periscope</span>
    {#if server.name}<span class="server">{server.name}</span>{/if}
  </div>
  <section class="card">
    {#if error === 'missing'}
      <h1>This Link Doesn't Work</h1>
      <p class="muted">This server didn't make it. Check it was copied whole, or ask for a new one.</p>
    {:else if error}
      <p class="error" role="alert">{error}</p>
    {:else if !info}
      <p class="muted">Loading…</p>
    {:else if info.used}
      <h1>Already Used</h1>
      <p class="muted">This link has added a computer already, and each one works once. Ask {info.inviter} for a new one.</p>
    {:else if !info.usable}
      <h1>This Link Has Run Out</h1>
      <p class="muted">
        {info.many ? 'This deploy key is off, or has added all the computers it may.' : 'Install links work for a day.'}
        Ask {info.inviter} for a new one.
      </p>
    {:else}
      <h1>Add This Computer</h1>
      <p class="muted">{info.inviter} invited this computer to their Periscope. Once it's in, they can reach it from anywhere.</p>

      {#if linux}
        <div class="step">
          <span class="n">1</span>
          <p>Open a terminal and paste this. It downloads the agent, joins, and starts it with your desktop.</p>
        </div>
        <Copy label="Install Command" value={command} />
        <div class="step">
          <span class="n">2</span>
          <p>When your desktop asks to share the screen, allow it. That's all.</p>
        </div>
      {:else}
        <div class="note">
          <Icon name="terminal" />
          <p>Periscope Agent runs on Linux for now; Windows and macOS are on the way. Open this link on the Linux computer you're adding.</p>
        </div>
        <Copy label="Install Link" value={url} />
      {/if}

      <details>
        <summary>Rather do it by hand?</summary>
        <div class="manual">
          <p class="muted">Download the agent for the computer's processor:</p>
          <div class="downloads">
            <a class="button" class:primary={linux && !arm} href="/downloads/periscope-agent-linux-x86_64" download>
              <Icon name="download" size={18} />Intel or AMD (x86_64)</a>
            <a class="button" class:primary={linux && arm} href="/downloads/periscope-agent-linux-aarch64" download>
              <Icon name="download" size={18} />ARM (aarch64)</a>
          </div>
          <p class="muted">Then, in the folder it's in, make it runnable, join and install:</p>
          <pre>chmod +x periscope-agent-linux-*
./periscope-agent-linux-* join {url}
./periscope-agent-linux-* install</pre>
        </div>
      </details>

      <p class="hint">
        {#if info.many}
          This link adds computers{info.left != null ? `, ${info.left} more` : ''}{info.expires ? `, ${expires}` : ''}.
        {:else}
          This link works once, {expires}.
        {/if}
      </p>
    {/if}
  </section>
</main>

<style>
  main { min-height: 100%; display: flex; flex-direction: column; align-items: center; gap: 28px; padding: 56px 16px; }
  .brand { display: flex; align-items: center; gap: 12px; font-size: 20px; font-weight: 700; flex-wrap: wrap; justify-content: center; }
  .server { padding-left: 12px; border-left: 1px solid var(--border-strong); font-weight: 500; color: var(--text-2); }
  .card { width: min(580px, 100%); display: flex; flex-direction: column; gap: 18px; padding: 32px;
    border: 1px solid var(--border); border-radius: 16px; background: var(--surface); }
  .step { display: flex; gap: 12px; align-items: flex-start; }
  .n { flex-shrink: 0; display: inline-flex; align-items: center; justify-content: center; width: 26px; height: 26px;
    border-radius: 50%; background: var(--accent-muted); color: var(--accent); font-size: 13px; font-weight: 700; }
  .note { display: flex; gap: 12px; padding: 14px; border-radius: var(--radius); background: var(--raised); color: var(--text-2); }
  .note :global(svg) { flex-shrink: 0; color: var(--accent); }
  details { border-top: 1px solid var(--border); padding-top: 14px; }
  summary { cursor: pointer; font-weight: 600; font-size: 14px; color: var(--text-2); }
  .manual { display: flex; flex-direction: column; gap: 12px; margin-top: 14px; }
  .downloads { display: flex; gap: 10px; flex-wrap: wrap; }
  pre { margin: 0; padding: 14px; border-radius: var(--radius); background: var(--canvas); border: 1px solid var(--border);
    font: 13px/1.6 var(--mono); white-space: pre-wrap; word-break: break-all; }
  .hint { font-size: 13px; color: var(--text-3); }
  @media (max-width: 520px) { .card { padding: 22px 18px; } }
</style>
