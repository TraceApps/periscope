<!-- The snippets: pick one to send it to this terminal, or add, edit and
     delete them. The app's snippets sheet, in the same words; kept in this
     browser (snippets.svelte.js). onSend(text): what to type. -->
<script>
  import { t } from './i18n.js';
  import Modal from './Modal.svelte';
  import Icon from './Icon.svelte';
  import MenuButton from './MenuButton.svelte';
  import { onDestroy } from 'svelte';
  import { snippets, addSnippet, updateSnippet, removeSnippet, putBackSnippet, payload } from './snippets.svelte.js';

  let { onSend = null, onClose } = $props();

  // The one being written: null, a blank new one, or one being edited.
  let editing = $state(null);
  let name = $state('');
  let command = $state('');
  let run = $state(true);

  function edit(s) {
    editing = s ?? { id: null };
    name = s?.name ?? '';
    command = s?.command ?? '';
    run = s?.run ?? true;
  }

  function save(close) {
    if (editing.id) updateSnippet(editing.id, name, command, run);
    else addSnippet(name, command, run);
    close();
  }

  function send(s, close) {
    close();
    onSend?.(payload(s));
  }

  // The one just deleted and where it was: said here for a while with Undo
  // (the page's toast would sit behind this dialog), as the app's sheet.
  let deleted = $state(null);
  let forget;
  function remove(s) {
    const at = snippets.list.findIndex((x) => x.id === s.id);
    if (at < 0) return;
    removeSnippet(s.id);
    clearTimeout(forget);
    deleted = { snippet: $state.snapshot(s), at };
    forget = setTimeout(() => (deleted = null), 8000);
  }
  function undo() {
    if (!deleted) return;
    clearTimeout(forget);
    putBackSnippet(deleted.snippet, deleted.at);
    deleted = null;
  }
  onDestroy(() => clearTimeout(forget));

  const ready = $derived(name.trim() !== '' && command.trim() !== '');
</script>

{#if editing}
  <Modal title={editing.id ? t('snippetsEdit') : t('snippetsNew')} onClose={() => (editing = null)}>
    {#snippet children()}
      <div class="field">
        <label for="snip-name">{t('snippetsName')}</label>
        <input id="snip-name" bind:value={name} maxlength="60" autocomplete="off" autofocus={!editing.id}>
      </div>
      <div class="field">
        <label for="snip-cmd">{t('snippetsCommand')}</label>
        <textarea id="snip-cmd" rows="4" bind:value={command} placeholder={t('snippetsCommandHint')} spellcheck="false"></textarea>
      </div>
      <label class="switch">
        <input type="checkbox" role="switch" class="toggle" bind:checked={run}>
        <span><b>{t('snippetsRun')}</b><span class="muted">{t('snippetsRunBody')}</span></span>
      </label>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button primary" type="button" disabled={!ready} onclick={() => save(close)}>{t('editorSave')}</button>
    {/snippet}
  </Modal>
{:else}
  <Modal title={t('snippetsTitle')} {onClose}>
    {#snippet children(close)}
      <div class="head">
        <p class="muted">{onSend ? t('snippetsSendBody') : t('snippetsManageBody')}</p>
        <button class="button small" type="button" onclick={() => edit(null)}><Icon name="plus" size={16} />{t('snippetsNew')}</button>
      </div>
      {#if deleted}
        <p class="deleted" role="status"><span>{t('snippetsDeleted', { name: deleted.snippet.name })}</span><button class="button text small" type="button" onclick={undo}>{t('commonUndo')}</button></p>
      {/if}
      {#if snippets.list.length}
        <ul class="list">
          {#each snippets.list as s (s.id)}
            <li>
              <button class="pick" type="button" onclick={() => (onSend ? send(s, close) : edit(s))}>
                <span class="glyph"><Icon name={s.run ? 'arrow-elbow-down-left' : 'text-align-left'} size={20} /></span>
                <span class="what"><b>{s.name}</b><span class="cmd">{s.command}</span></span>
              </button>
              <MenuButton label={t('commonMore')} items={[
                { label: t('commonEdit'), icon: 'pencil-simple', run: () => edit(s) },
                { label: t('commonDelete'), icon: 'trash', danger: true, run: () => remove(s) },
              ]} />
            </li>
          {/each}
        </ul>
      {:else}
        <p class="empty">{t('snippetsEmpty')}</p>
      {/if}
    {/snippet}
  </Modal>
{/if}

<style>
  .head { display: flex; align-items: center; justify-content: space-between; gap: var(--s3); flex-wrap: wrap; }
  .head p { margin: 0; flex: 1 1 220px; }
  .deleted { display: flex; align-items: center; justify-content: space-between; gap: var(--s3); margin: var(--s3) 0 0; padding: var(--s1) var(--s1) var(--s1) var(--s3);
    border-radius: var(--r-sm); background: var(--high); font-size: var(--fs-body); }
  .deleted span { min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .field { display: flex; flex-direction: column; gap: var(--s2); font-size: var(--fs-meta); font-weight: 600; }
  textarea { resize: vertical; min-height: 96px; font-family: var(--mono); font-size: var(--fs-meta); }
  .switch { display: flex; flex-direction: row-reverse; justify-content: space-between; gap: var(--s3); align-items: flex-start; cursor: pointer; }
  .switch > span { display: flex; flex-direction: column; gap: 2px; font-size: var(--fs-body); }
  .switch .muted { font-size: var(--fs-meta); }
  .switch .toggle { margin-top: 3px; }
  /* No overflow clipping: each row's menu opens past the list's edge. */
  .list { margin: 0; padding: 0; list-style: none; border: 1px solid var(--border); border-radius: var(--r-md); }
  .list li:first-child .pick { border-top-left-radius: var(--r-md); }
  .list li:last-child .pick { border-bottom-left-radius: var(--r-md); }
  .list li { display: flex; align-items: center; gap: var(--s1); padding-right: 6px; border-bottom: 1px solid var(--border); }
  .list li:last-child { border-bottom: 0; }
  .pick { display: flex; align-items: center; gap: var(--s3); flex: 1; min-width: 0; min-height: var(--min-tap); padding: 10px var(--s3);
    border: 0; background: none; color: var(--text); text-align: left; font: inherit; cursor: pointer; }
  .pick:hover { background: var(--high); }
  .glyph { display: inline-flex; color: var(--accent); flex: none; }
  .what { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
  .cmd { font-family: var(--mono); font-size: var(--fs-caption); color: var(--text-2); overflow: hidden; display: -webkit-box;
    -webkit-line-clamp: 2; -webkit-box-orient: vertical; white-space: pre-wrap; overflow-wrap: anywhere; }
  .empty { margin: 0; padding: 14px var(--s4); border: 1px dashed var(--border); border-radius: var(--r-md); color: var(--text-2); font-size: var(--fs-body); }
</style>
