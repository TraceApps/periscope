<!-- Helping someone who isn't on this server: a code to read out (they
     type it at this server's /help), or a link to send them; then their
     computer, once they've run it, ready to connect to. -->
<script>
  import { api } from '../lib/api.js';
  import Copy from '../lib/Copy.svelte';
  import Icon from '../lib/Icon.svelte';
  import Modal from '../lib/Modal.svelte';
  import { sessionTarget } from '../lib/pwa.js';

  let { onClose } = $props();

  let link = $state(null);
  let ready = $state(null);
  // They've opened the help page.
  let opened = $state(false);
  // The page, as it's read out: no https://.
  const page = $derived(link?.code_page?.replace(/^https?:\/\//, '') ?? '');
  let error = $state('');
  let busy = $state(false);

  async function make() {
    busy = true;
    error = '';
    try {
      link = await api('POST', '/join-links', { help: true });
    } catch (e) {
      error = e.message;
    }
    busy = false;
  }

  // Watches for their computer coming up, while the link is out.
  $effect(() => {
    if (!link || ready) return;
    const token = link.token;
    const every = setInterval(async () => {
      try {
        const s = await api('GET', `/join-links/${token}`);
        opened = s.opened;
        if (s.joined && s.online) ready = { name: s.joined, id: s.device };
      } catch {}
    }, 2000);
    return () => clearInterval(every);
  });
</script>

<Modal title={ready ? `${ready.name} Is Ready` : 'Help Someone'} {onClose}>
  {#snippet children()}
    {#if ready}
      <div class="done">
        <span class="tick"><Icon name="check" size={28} /></span>
        <p><strong>{ready.name}</strong> is waiting for you.</p>
        <p class="muted">When you connect, their computer asks them to allow you. It's in your computers until they close it.</p>
      </div>
    {:else if link}
      <p class="muted">Ask them to open <strong class="page">{page}</strong> and type this code:</p>
      <div class="code" aria-label="Code {link.code}">{link.code.slice(0, 3)}<span></span>{link.code.slice(3, 6)}<span></span>{link.code.slice(6)}</div>
      <p class="hint">It works once, within the hour. Nothing is installed, and it ends when they close it.</p>
      <details>
        <summary>Or Send a Link</summary>
        <Copy label="Help Link" value={link.url} />
        <Copy label="Or the Command" value={link.command} />
      </details>
      <div class="waiting" role="status">
        <span class="pulse"></span>{opened ? "They've opened the page. Waiting for them to run it…" : 'Waiting for them to open the page…'}
      </div>
    {:else}
      <p class="muted">
        For someone who isn't on this server: a friend, or a relative. You read them a code to type at this server's
        help page (or send a link), they run what it shows, allow you in when their computer asks, and it's over when
        they close it.
      </p>
      {#if error}<p class="error" role="alert">{error}</p>{/if}
    {/if}
  {/snippet}
  {#snippet footer(close)}
    {#if ready}
      <button class="button text" type="button" onclick={close}>Later</button>
      <a class="button primary" href="/connect/{ready.id}" target={sessionTarget()} rel="noopener" onclick={close}>Connect</a>
    {:else if link}
      <button class="button" type="button" onclick={close}>Close</button>
    {:else}
      <button class="button text" type="button" onclick={close}>Cancel</button>
      <button class="button primary" type="button" disabled={busy} onclick={make}><Icon name="link" size={18} />Get a Code</button>
    {/if}
  {/snippet}
</Modal>

<style>
  .hint { font-size: 13px; color: var(--text-3); }
  .page { color: var(--text); overflow-wrap: anywhere; }
  .code { display: flex; justify-content: center; align-items: center; gap: 0; padding: 18px; border-radius: var(--r-md);
    background: var(--surface); border: 1px solid var(--border); font-family: var(--mono); font-size: clamp(26px, 7vw, 38px); font-weight: 700;
    letter-spacing: 4px; color: var(--accent); }
  .code span { width: 14px; }
  details { display: flex; flex-direction: column; gap: 12px; }
  details[open] { padding-bottom: 4px; }
  summary { cursor: pointer; color: var(--text-2); font-weight: 500; font-size: 14px; margin-bottom: 10px; }
  .waiting { display: flex; align-items: center; gap: 10px; padding: 12px 14px; border-radius: var(--r-md);
    background: var(--surface); color: var(--text-2); font-size: 14px; }
  .pulse { width: 8px; height: 8px; border-radius: 50%; background: var(--accent-fill); animation: pulse 1.4s ease-in-out infinite; }
  @keyframes pulse { 50% { opacity: 0.25; } }
  @media (prefers-reduced-motion: reduce) { .pulse { animation: none; } }
  .done { display: flex; flex-direction: column; align-items: center; gap: 10px; padding: 8px 0; text-align: center; }
  .tick { display: inline-flex; padding: 12px; border-radius: 50%; background: var(--accent-muted); color: var(--accent); }
</style>
