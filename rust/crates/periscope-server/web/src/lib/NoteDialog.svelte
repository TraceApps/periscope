<!-- Leave a Note, as the app's LeaveNoteDialog: a note for whoever uses the
     computer, shown on a card there once nobody's connected. What it is,
     the note (its count, and why not when it's too long), and Cancel then
     Leave Note. An agent from before notes is said, and the note is kept
     on the server until it's updated. -->
<script>
  import Modal from './Modal.svelte';
  import { api } from './api.js';
  import { toast } from './toast.svelte.js';
  import { t } from './i18n.js';
  import { NOTE_MOST, noteCheck, noteLength, noteGapKey, noteGapText } from './notes.js';

  let { id, host, online, agent = 'ok', onClose } = $props();
  let text = $state('');
  let busy = $state(false);
  let error = $state('');
  const state = $derived(noteCheck(text));
  const gap = $derived(noteGapKey(agent));

  async function leave(close) {
    if (state !== 'ok' || busy) return;
    busy = true;
    error = '';
    try {
      await api('POST', `/devices/${id}/notes`, { text });
      close(true);
      toast(online && !gap ? t('noteLeft', { host }) : t('noteLeftOffline', { host }));
    } catch (e) {
      error = e.message || t('noteFailed');
    }
    busy = false;
  }
</script>

<Modal title={t('noteLeave')} {onClose}>
  {#snippet children()}
    <p class="muted">{t('noteDialogBody', { host })}</p>
    {#if gap}<p class="gap" role="note">{noteGapText(gap, host)}</p>{/if}
    <div class="field">
    <!-- svelte-ignore a11y_autofocus -->
    <textarea aria-label={t('noteLeave')} rows="5" placeholder={t('noteHint')} bind:value={text} oninput={() => (error = '')} autofocus class:over={state === 'long'} aria-invalid={state === 'long'}
      onkeydown={(e) => { if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) { e.preventDefault(); document.getElementById('note-go')?.click(); } }}></textarea>
    </div>
    <div class="under">
      {#if state === 'long'}<span class="error" role="alert">{t('noteTooLong', { most: NOTE_MOST })}</span>{:else if error}<span class="error" role="alert">{error}</span>{/if}
      <span class="count" class:over={state === 'long'} aria-live="polite">{t('noteCounter', { count: noteLength(text), most: NOTE_MOST })}</span>
    </div>
  {/snippet}
  {#snippet footer(close)}
    <button class="button text" type="button" onclick={() => close(true)}>{t('commonCancel')}</button>
    <button class="button primary" id="note-go" type="button" disabled={state !== 'ok' || busy} onclick={() => leave(close)}>{t('noteSend')}</button>
  {/snippet}
</Modal>

<style>
  p { margin: 0 0 var(--s3); }
  .gap { padding: var(--s2) var(--s3); border-radius: var(--r-sm); background: var(--accent-muted); color: var(--text); font-size: var(--fs-meta); }
  textarea { display: block; width: 100%; box-sizing: border-box; min-height: 132px; max-height: 50vh; resize: vertical; line-height: 1.45; }
  .field textarea.over { border-color: var(--danger); }
  .under { display: flex; gap: var(--s3); align-items: baseline; margin-top: 6px; font-size: var(--fs-meta); }
  .error { color: var(--danger); }
  .count { margin-left: auto; color: var(--text-3); font-variant-numeric: tabular-nums; }
  .count.over { color: var(--danger); }
</style>
