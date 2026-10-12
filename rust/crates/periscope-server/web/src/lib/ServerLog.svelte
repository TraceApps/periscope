<!-- Server > Diagnostics (admins): the latest lines the server wrote to its
     log (kept in memory, the last 2,000), newest at the bottom, as the app's
     Server > Server Log shows them. A filter box,
     Wake Only (the `wake:` lines every wake writes), Copy, Download and
     Refresh. -->
<script>
  import { tick } from 'svelte';
  import Icon from './Icon.svelte';
  import Spinner from './Spinner.svelte';
  import LoadError from './LoadError.svelte';
  import { toast } from './toast.svelte.js';

  let text = $state(null);
  let loadError = $state('');
  let busy = $state(false);
  let query = $state('');
  let wakeOnly = $state(false);
  let box = $state(null);

  async function load() {
    busy = true;
    loadError = '';
    try {
      const res = await fetch(`/api/server-log${wakeOnly ? '?filter=wake' : ''}`, { credentials: 'same-origin', cache: 'no-store' });
      if (!res.ok) {
        const data = await res.json().catch(() => ({}));
        throw new Error(data.error || `The server answered ${res.status}.`);
      }
      text = await res.text();
      // Newest at the bottom, in view.
      await tick();
      if (box) box.scrollTop = box.scrollHeight;
    } catch (e) {
      loadError = e.message;
    }
    busy = false;
  }
  $effect(() => {
    wakeOnly;
    load();
  });

  const shown = $derived.by(() => {
    const lines = (text ?? '').split('\n').filter((l) => l !== '');
    const q = query.trim().toLowerCase();
    return q ? lines.filter((l) => l.toLowerCase().includes(q)) : lines;
  });

  async function copy() {
    try {
      await navigator.clipboard.writeText(shown.join('\n') + '\n');
      toast('Copied.');
    } catch {
      toast("Couldn't copy. Use Download instead.", { error: true });
    }
  }

  function download() {
    const d = new Date();
    const p = (n) => String(n).padStart(2, '0');
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([shown.join('\n') + '\n'], { type: 'text/plain' }));
    a.download = `periscope-server-log-${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}-${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}.txt`;
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  }
</script>

<section class="card" aria-labelledby="server-log">
  <h2 id="server-log">Server Log</h2>
  <p class="muted">The latest lines the server wrote, newest at the bottom: every wake (who asked, the MAC and address it went to, the route and what came of it), web terminals and desktops, and errors. Kept in memory only, so a restart clears it. Share it when asking for help with something that doesn't work.</p>
  <div class="tools">
    <label class="search">
      <span class="visually-hidden">Filter the log</span>
      <Icon name="magnifying-glass" size={18} />
      <input type="search" placeholder="Filter" bind:value={query}>
    </label>
    <label class="switch">
      <input type="checkbox" role="switch" class="toggle" bind:checked={wakeOnly}>
      <span>Wake Only</span>
    </label>
  </div>
  {#if loadError}
    <LoadError error={loadError} onRetry={load} {busy} />
  {:else if text === null}
    <Spinner />
  {:else}
    <!-- Focusable so it scrolls from the keyboard. -->
    <!-- svelte-ignore a11y_no_noninteractive_tabindex -->
    <pre class="log" bind:this={box} tabindex="0" aria-label="Server log">{#if shown.length}{shown.join('\n')}{:else}<span class="none">{query.trim() ? 'No lines match.' : wakeOnly ? 'No wakes since the server started.' : 'Nothing logged since the server started.'}</span>{/if}</pre>
    <span class="hint">{shown.length === 1 ? '1 line' : `${shown.length} lines`}</span>
  {/if}
  <div class="end">
    <!-- Copy is what asking for help needs: the main one. -->
    <button class="button text" type="button" disabled={busy} onclick={load}><Icon name="arrow-clockwise" size={18} />Refresh</button>
    <button class="button" type="button" disabled={!shown.length} onclick={download}><Icon name="download-simple" size={18} />Download</button>
    <button class="button primary" type="button" disabled={!shown.length} onclick={copy}><Icon name="copy" size={18} />Copy</button>
  </div>
</section>

<style>
  .card { display: flex; flex-direction: column; gap: 16px; padding: 24px; border: 1px solid var(--border); border-radius: var(--r-md);
    background: var(--surface); column-span: all; }
  .tools { display: flex; align-items: center; gap: 16px; flex-wrap: wrap; }
  .search { display: flex; align-items: center; gap: 10px; flex: 1 1 240px; max-width: 420px; height: 44px; padding: 0 14px;
    border-radius: var(--r-md); background: var(--raised); border: 1px solid var(--border-strong); color: var(--text-3); }
  .search input { flex-grow: 1; min-width: 0; border: 0; outline: 0; background: transparent; color: var(--text); font-size: 14px; }
  /* The switch on the right of its words, as everywhere (the app's too). */
  .switch { display: flex; flex-direction: row-reverse; align-items: center; gap: 10px; cursor: pointer; font-size: 14px; font-weight: 600; }
  .log { margin: 0; height: min(460px, 60vh); overflow: auto; padding: 12px 14px; border: 1px solid var(--border); border-radius: var(--r-md);
    background: var(--raised); font-family: var(--mono); font-size: 12px; line-height: 1.55; white-space: pre-wrap; overflow-wrap: anywhere; }
  .log:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .none { color: var(--text-3); }
  .hint { font-size: 13px; color: var(--text-3); margin-top: -8px; }
  .end { display: flex; justify-content: flex-end; align-items: center; gap: 10px; flex-wrap: wrap; }
</style>
