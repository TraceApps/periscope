<!-- Who is connected to which computer right now, and for how long: every
     session for an admin, those on your own computers for anyone else. Ending
     one lets the viewer go (they can connect again; this isn't a ban). -->
<script>
  import { api } from '../lib/api.js';
  import Modal from '../lib/Modal.svelte';
  import OsBadge from '../lib/OsBadge.svelte';
  import Empty from '../lib/Empty.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import { toast } from '../lib/toast.svelte.js';

  let { user } = $props();

  let sessions = $state(null);
  let error = $state('');
  let loadError = $state('');
  let ending = $state(null);
  let busy = $state(false);
  // Ticks so the durations count up without asking again.
  let now = $state(Date.now() / 1000);

  async function load() {
    try {
      sessions = (await api('GET', '/sessions')).sessions;
      loadError = '';
    } catch (e) {
      loadError = e.message;
    }
  }

  // Asked again every few seconds while this page is in view, and not when
  // the tab is hidden.
  $effect(() => {
    load();
    const every = setInterval(() => {
      now = Date.now() / 1000;
      if (!document.hidden && Math.floor(now) % 4 === 0) load();
    }, 1000);
    const back = () => { if (!document.hidden) load(); };
    document.addEventListener('visibilitychange', back);
    return () => { clearInterval(every); document.removeEventListener('visibilitychange', back); };
  });

  const length = (since) => {
    const s = Math.max(0, Math.floor(now - since));
    if (s < 60) return `${s} s`;
    if (s < 3600) return `${Math.floor(s / 60)} min`;
    const h = Math.floor(s / 3600);
    const m = Math.floor((s % 3600) / 60);
    return m ? `${h} h ${m} min` : `${h} h`;
  };

  async function end(close) {
    busy = true;
    try {
      await api('POST', `/devices/${ending.device_id}/disconnect`);
      toast(`${ending.viewer}'s session on ${ending.device} ended.`);
      close();
      // The computer says it's free a moment later.
      setTimeout(load, 1500);
      await load();
    } catch (e) {
      error = e.message;
      close();
    }
    busy = false;
  }
</script>

<div class="head">
  <h1>Sessions</h1>
  <p class="muted">{user.role === 'admin' ? 'Everyone connected right now.' : 'Who is connected to your computers right now.'}</p>
</div>

{#if error}<p class="error" role="alert">{error}</p>{/if}
{#if loadError}<LoadError error={loadError} onRetry={load} />{/if}

{#if !sessions && !loadError}
  <Spinner />
{:else if sessions && !sessions.length}
  <Empty icon="sessions" title="Nobody Is Connected Right Now">
    When someone opens one of {user.role === 'admin' ? 'the' : 'your'} computers, they show up here with how long
    they've been on, and you can end the session.
  </Empty>
{/if}

{#if sessions?.length}
  <ul class="list">
    {#each sessions as s (s.device_id)}
      <li>
        <OsBadge id={s.os} size={40} />
        <div class="what">
          <span class="viewer">{s.viewer}</span>
          <span class="sub">on <b>{s.device}</b>{user.role === 'admin' ? ` · ${s.owner}` : ''}</span>
        </div>
        <span class="time">{length(s.since)}</span>
        <button class="button small" type="button" onclick={() => (ending = s)}>End Session</button>
      </li>
    {/each}
  </ul>
{/if}

{#if ending}
  <Modal title="End This Session?" onClose={() => (ending = null)}>
    {#snippet children()}
      <p class="muted"><b>{ending.viewer}</b> is let go from <b>{ending.device}</b>. They can connect again; this doesn't block them. To stop someone for good, share the computer with fewer people or remove their account.</p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>Cancel</button>
      <button class="button danger" type="button" disabled={busy} onclick={() => end(close)}>End Session</button>
    {/snippet}
  </Modal>
{/if}

<style>
  .head { display: flex; flex-direction: column; gap: 6px; margin-bottom: 24px; }
  .list { list-style: none; margin: 0; padding: 0; border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--surface); overflow: hidden; }
  li { display: flex; align-items: center; gap: 14px; padding: 12px 18px; border-bottom: 1px solid var(--border); }
  li:last-child { border-bottom: 0; }
  .what { display: flex; flex-direction: column; min-width: 0; flex-grow: 1; gap: 2px; }
  .viewer { font-weight: 600; overflow-wrap: anywhere; }
  .sub { font-size: 13px; color: var(--text-3); overflow-wrap: anywhere; }
  .time { font-variant-numeric: tabular-nums; color: var(--text-2); font-size: 14px; white-space: nowrap; }
  @media (max-width: 520px) { li { flex-wrap: wrap; } .time { margin-left: auto; } }
</style>
