<!-- A computer's agent log (Diagnostics on its page): fetched once when
     it opens (and again with Refresh), newest at the bottom, with a filter
     box, Copy and Download from the same text, as the Server Log has them
     and the app's computer page shows them. -->
<script>
  import { onMount, tick } from 'svelte';
  import Icon from './Icon.svelte';
  import Modal from './Modal.svelte';
  import Spinner from './Spinner.svelte';
  import LoadError from './LoadError.svelte';
  import { toast } from './toast.svelte.js';

  let { device, onClose } = $props();

  let text = $state(null);
  let loadError = $state('');
  let busy = $state(false);
  let query = $state('');
  let box = $state(null);

  async function load() {
    busy = true;
    loadError = '';
    try {
      const res = await fetch(`/api/devices/${device.id}/logs`, { credentials: 'same-origin', cache: 'no-store' });
      if (!res.ok) throw new Error((await res.json().catch(() => null))?.error ?? `${device.name} didn't send its log.`);
      text = await res.text();
      // Newest at the bottom, in view.
      await tick();
      if (box) box.scrollTop = box.scrollHeight;
    } catch (e) {
      loadError = e.message;
    }
    busy = false;
  }
  // Once on opening, not on every refresh of the page behind (which hands
  // the dialog a new device every few seconds).
  onMount(load);

  // Split and lowered once per log, not on every key in the filter.
  const lines = $derived((text ?? '').split('\n').filter((l) => l !== ''));
  const lowered = $derived(lines.map((l) => l.toLowerCase()));
  const shown = $derived.by(() => {
    const q = query.trim().toLowerCase();
    return q ? lines.filter((_, i) => lowered[i].includes(q)) : lines;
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
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([shown.join('\n') + '\n'], { type: 'text/plain' }));
    a.download = `${device.name}-periscope-agent-${new Date().toLocaleDateString('sv')}.log`;
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  }
</script>

<Modal title="Agent Log" wide onClose={() => onClose()}>
  {#snippet children()}
    <p class="muted">What the agent on {device.name} logged in the last day, newest at the bottom. Share it with whoever's helping you.</p>
    <label class="search">
      <span class="visually-hidden">Filter the log</span>
      <Icon name="search" size={18} />
      <input type="search" placeholder="Filter" bind:value={query}>
    </label>
    {#if loadError}
      <LoadError error={loadError} onRetry={load} {busy} />
    {:else if text === null}
      <Spinner />
    {:else}
      <!-- Focusable so it scrolls from the keyboard. -->
      <!-- svelte-ignore a11y_no_noninteractive_tabindex -->
      <pre class="log" bind:this={box} tabindex="0" aria-label="Agent log">{#if shown.length}{shown.join('\n')}{:else}<span class="none">{query.trim() ? 'No lines match.' : 'Nothing logged yet.'}</span>{/if}</pre>
      <span class="hint">{shown.length === 1 ? '1 line' : `${shown.length} lines`}</span>
    {/if}
  {/snippet}
  {#snippet footer()}
    <button class="button text" type="button" disabled={busy} onclick={load}><Icon name="refresh" size={18} />Refresh</button>
    <button class="button" type="button" disabled={!shown.length} onclick={copy}><Icon name="copy" size={18} />Copy</button>
    <button class="button primary" type="button" disabled={!shown.length} onclick={download}><Icon name="download" size={18} />Download</button>
  {/snippet}
</Modal>

<style>
  .search { display: flex; align-items: center; gap: 10px; max-width: 420px; height: 44px; padding: 0 14px;
    border-radius: var(--radius); background: var(--surface); border: 1px solid var(--border-strong); color: var(--text-3); }
  .search input { flex-grow: 1; min-width: 0; border: 0; outline: 0; background: transparent; color: var(--text); font-size: 14px; }
  .log { margin: 0; height: min(460px, 55vh); overflow: auto; padding: 12px 14px; border: 1px solid var(--border); border-radius: var(--radius);
    background: var(--surface); font-family: var(--mono); font-size: 12px; line-height: 1.55; white-space: pre-wrap; overflow-wrap: anywhere; }
  .log:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .none { color: var(--text-3); }
  .hint { font-size: 13px; color: var(--text-3); margin-top: -8px; }
</style>
