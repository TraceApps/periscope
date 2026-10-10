<!-- A help link, opened by the person being helped: no sign-in, nothing
     installed. They run one command, allow their helper in when their
     computer asks, and close it when they're done. At /help alone, they
     type the nine-digit code their helper read out, and it's the same. -->
<script>
  import Spinner from '../lib/Spinner.svelte';
  import { api } from '../lib/api.js';
  import Copy from '../lib/Copy.svelte';
  import Icon from '../lib/Icon.svelte';
  import Logo from '../lib/Logo.svelte';
  import { server } from '../lib/server.svelte.js';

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
  const linux = /Linux|X11|CrOS/.test(ua) && !/Android/.test(ua);
</script>

<main>
  <div class="brand">
    <Logo size={36} /><span>Periscope</span>
    {#if server.name}<span class="server">{server.name}</span>{/if}
  </div>
  <section class="card">
    {#if !token}
      <h1>Get Help</h1>
      <p class="muted">Type the code the person helping you gave you.</p>
      <form class="code" onsubmit={useCode}>
        <input aria-label="Code" inputmode="numeric" autocomplete="one-time-code" placeholder="000 000 000" value={code}
          oninput={typed}>
        <button class="button primary" disabled={checking || digits.length < 9}>Continue</button>
      </form>
      {#if codeError}<p class="error" role="alert">{codeError}</p>{/if}
    {:else if error === 'missing' || (info && !info.help)}
      <h1>This Link Doesn't Work</h1>
      <p class="muted">It isn't a help link from this server. Check it was copied whole, or ask for a new one.</p>
    {:else if error}
      <p class="error" role="alert">{error}</p>
    {:else if !info}
      <Spinner />
    {:else if info.used}
      <h1>Already Used</h1>
      <p class="muted">Each help link works once. If you still need help, ask {info.inviter} for a new one.</p>
    {:else if !info.usable}
      <h1>This Link Has Run Out</h1>
      <p class="muted">Help links work for an hour. Ask {info.inviter} for a new one.</p>
    {:else}
      <h1>Get Help from {info.inviter}</h1>
      <p class="muted">
        {info.inviter} can see and control this computer, to help, once you allow it. Nothing is installed, and it
        ends when you close the window it runs in.
      </p>

      {#if linux}
        <div class="step">
          <span class="n">1</span>
          <p>Open a terminal (Ctrl+Alt+T on most computers), paste this, and press Enter.</p>
        </div>
        <Copy label="Command" value={command} />
        <div class="step">
          <span class="n">2</span>
          <p>When your computer asks whether to let {info.inviter} in, choose Allow. First, it may ask to share your screen.</p>
        </div>
        <div class="step">
          <span class="n">3</span>
          <p>When you're done, close the terminal. {info.inviter} can't connect again after that.</p>
        </div>
      {:else}
        <div class="note">
          <Icon name="terminal" />
          <p>Periscope's help works on Linux for now; Windows and macOS are on the way. Open this link on the Linux computer you need help with.</p>
        </div>
      {/if}
      <p class="hint">This link works once, within the hour.</p>
    {/if}
  </section>
</main>

<style>
  main { min-height: 100%; display: flex; flex-direction: column; align-items: center; gap: 28px; padding: 56px 16px; }
  .brand { display: flex; align-items: center; gap: 12px; font-size: 20px; font-weight: 700; flex-wrap: wrap; justify-content: center; }
  .server { padding-left: 12px; border-left: 1px solid var(--border-strong); font-weight: 500; color: var(--text-2); }
  .card { width: min(580px, 100%); display: flex; flex-direction: column; gap: 18px; padding: 32px;
    border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); }
  .step { display: flex; gap: 12px; align-items: flex-start; }
  .n { flex-shrink: 0; display: inline-flex; align-items: center; justify-content: center; width: 26px; height: 26px;
    border-radius: 50%; background: var(--accent-muted); color: var(--accent); font-size: 13px; font-weight: 700; }
  .note { display: flex; gap: 12px; padding: 14px; border-radius: var(--r-md); background: var(--raised); color: var(--text-2); }
  .note :global(svg) { flex-shrink: 0; color: var(--accent); }
  .hint { font-size: 13px; color: var(--text-3); }
  .code { display: flex; gap: 12px; flex-wrap: wrap; }
  .code input { flex: 1 1 180px; min-width: 0; height: 56px; padding: 0 16px; border-radius: var(--r-md); border: 1px solid var(--border);
    background: var(--field); color: var(--text); font-family: var(--mono); font-size: clamp(20px, 6vw, 28px); letter-spacing: 3px; text-align: center; }
  .code input:focus { outline: 2px solid transparent; border-color: var(--accent); box-shadow: inset 0 0 0 0.5px var(--accent); }
  .code .button { height: 56px; }
  @media (max-width: 520px) { .card { padding: 22px 18px; } }
  /* A phone: the code on its own line, all nine digits in sight, then Continue. */
  @media (max-width: 480px) { .code { flex-direction: column; } .code input, .code .button { flex: none; width: 100%; } }
</style>
