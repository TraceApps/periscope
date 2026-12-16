<!-- Notes Left, on a computer's page, as the app's NotesLeft: the last few
     notes left for whoever uses it (each person sees their own; its owner
     and admins everyone's), each with how it's doing (Waiting for it,
     Delivered, Read, and when) and Delete while it's unread, asked first.
     Nothing shows until there's a note. Kept current while in sight. -->
<script>
  import Modal from './Modal.svelte';
  import Icon from './Icon.svelte';
  import { api } from './api.js';
  import { ago } from './time.js';
  import { toast } from './toast.svelte.js';
  import { t } from './i18n.js';
  import { noteState } from './notes.js';

  let { id, host, bump = 0, onAgent = () => {} } = $props();
  let notes = $state([]);
  let error = $state('');
  let deleting = $state(null);
  let busy = $state(false);

  async function load() {
    try {
      const r = await api('GET', `/devices/${id}/notes`);
      notes = r.notes ?? [];
      onAgent(r.agent);
      error = '';
    } catch (e) {
      error = e.message;
    }
  }
  $effect(() => {
    void bump;
    load();
    const every = setInterval(() => { if (document.visibilityState === 'visible') load(); }, 10000);
    // Back in sight (another tab, a minimized window): current at once.
    const seen = () => { if (document.visibilityState === 'visible') load(); };
    document.addEventListener('visibilitychange', seen);
    return () => { clearInterval(every); document.removeEventListener('visibilitychange', seen); };
  });

  function status(n) {
    switch (noteState(n)) {
      case 'read': return { cls: 'read', text: t('noteRead', { when: ago(n.read_at) }) };
      case 'delivered': return { cls: 'delivered', text: t('noteDelivered', { when: ago(n.delivered_at) }) };
      default: return { cls: 'waiting', text: t('noteWaiting', { host }) };
    }
  }

  // As the app's: the confirm closes either way, what happened is said,
  // and the list is read again (a note read meanwhile can't be deleted).
  async function remove(close) {
    busy = true;
    try {
      await api('DELETE', `/devices/${id}/notes/${deleting.id}`);
      close(true);
      toast(t('noteDeleted'));
    } catch (e) {
      close(true);
      toast(e.message || t('noteDeleteFailed'), { error: true });
    } finally {
      busy = false;
      await load();
    }
  }
</script>

{#if notes.length || error}
  <section class="card" aria-labelledby="notes-left">
    <h2 id="notes-left">{t('notesLeftTitle')}</h2>
    <div class="rows">
      {#if error}
        <div class="row">
          <span class="tile"><Icon name="cloud-slash" size={18} /></span>
          <span class="text">{t('notesLeftFailed')}</span>
          <button class="button small text" type="button" onclick={load}>{t('manageTryAgain')}</button>
        </div>
      {/if}
      {#each notes as n (n.id)}
        {@const s = status(n)}
        <div class="row">
          <span class="tile"><Icon name="note-pencil" size={18} /></span>
          <span class="text">
            <span class="note">{n.text}</span>
            <span class="meta"><span>{n.mine ? t('noteFromYou', { when: ago(n.created) }) : t('noteFrom', { name: n.from, when: ago(n.created) })}</span><span class="state {s.cls}"><i aria-hidden="true"></i>{s.text}</span></span>
          </span>
          {#if n.can_delete}
            <button class="button small text" type="button" onclick={() => (deleting = n)}>{t('commonDelete')}</button>
          {/if}
        </div>
      {/each}
    </div>
  </section>
{/if}

{#if deleting}
  <Modal title={t('noteDeleteTitle')} onClose={() => (deleting = null)}>
    {#snippet children()}
      <p class="muted">{t('noteDeleteBody', { host })}</p>
      <blockquote>{deleting.text}</blockquote>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button danger" type="button" disabled={busy} onclick={() => remove(close)}>{t('commonDelete')}</button>
    {/snippet}
  </Modal>
{/if}

<style>
  /* A section of the computer's page, as its others are (ShareLinks). */
  .card { display: flex; flex-direction: column; gap: var(--s3); margin-bottom: 28px; }
  h2 { margin: 0; font-size: var(--fs-name); font-weight: 700; }
  .rows { border-top: 1px solid var(--border); }
  .row { display: flex; align-items: flex-start; gap: var(--s3); padding: var(--s3) 0; border-bottom: 1px solid var(--border); }
  .tile { flex: none; display: grid; place-items: center; width: 32px; height: 32px; border-radius: var(--r-sm); background: var(--accent-muted); color: var(--accent); }
  .text { flex: 1; display: flex; flex-direction: column; gap: 4px; min-width: 0; }
  .note { color: var(--text); white-space: pre-wrap; overflow-wrap: anywhere; display: -webkit-box; -webkit-line-clamp: 3; line-clamp: 3; -webkit-box-orient: vertical; overflow: hidden; }
  .meta { display: flex; flex-wrap: wrap; gap: 4px var(--s3); font-size: var(--fs-meta); color: var(--text-3); }
  .state { display: inline-flex; align-items: center; gap: 6px; font-weight: 600; }
  .state i { width: 7px; height: 7px; border-radius: 50%; box-sizing: border-box; }
  .state.waiting { color: var(--text-2); }
  .state.waiting i { border: 1.5px solid currentColor; }
  .state.delivered { color: var(--accent); }
  .state.delivered i { background: currentColor; }
  .state.read { color: var(--online); }
  .state.read i { background: currentColor; }
  .button.small { height: 34px; padding: 0 14px; font-size: var(--fs-body); white-space: nowrap; flex: none; margin-top: -1px; }
  blockquote { margin: 0; padding: var(--s2) var(--s3); border-left: 3px solid var(--border-strong); color: var(--text-2); white-space: pre-wrap; overflow-wrap: anywhere; max-height: 30vh; overflow: auto; }
</style>
