<!-- Sharing, the one sheet for a computer, a saved host or a group, as the
     app's: who could have it (found by a search once there are many), who
     does, Everyone on This Server where that applies, and for a computer what
     each may do. onSave({ everyone, people, rights }) saves; onClose(true)
     once it has. -->
<script>
  import Avatar from './Avatar.svelte';
  import { untrack } from 'svelte';
  import { api } from './api.js';
  import { t } from './i18n.js';
  import Modal from './Modal.svelte';
  import Spinner from './Spinner.svelte';
  import Icon from './Icon.svelte';

  // title, body: what it is and what sharing it means. owner: who has it
  // anyway (left out). current(): { everyone, people, rights }. everyoneToo:
  // offer Everyone on This Server. withRights: Control, Files, Clipboard.
  // admin: says how to get people to share with, when there are none.
  let { title, body, owner = null, current, onSave, onClose, everyoneToo = false, withRights = false, admin = false } = $props();

  let people = $state(null);
  let chosen = $state([]);
  let everyone = $state(false);
  // Bits for control (1), files (2) and the clipboard (4), all of them
  // unless it's said; the agent holds to it.
  let rights = $state({});
  let query = $state('');
  let busy = $state(false);
  let error = $state('');
  // Who could have it, or who does, couldn't be read: nothing to save over.
  let loadFailed = $state(false);
  let saved = false;
  const KINDS = [[1, t('rightControl'), t('shareRightControlHint')], [2, t('rightFiles'), t('shareRightFilesHint')], [4, t('rightClipboard'), t('shareRightClipboardHint')]];
  const rightsOf = (id) => rights[id] ?? 7;
  const flip = (id, bit) => (rights = { ...rights, [id]: rightsOf(id) ^ bit });
  const summary = (id) => {
    const r = rightsOf(id);
    return r === 7 ? t('shareFullAccess') : r === 0 ? t('shareViewOnly') : t('shareRightsOnly', { rights: KINDS.filter(([b]) => r & b).map(([, label]) => label).join(', ') });
  };

  // Once, when it opens: read untracked, so the page behind refreshing
  // what it was opened for doesn't undo choices being made.
  $effect(() => {
    untrack(() => Promise.all([api('GET', '/people/directory'), current()]))
      .then(([dir, now]) => {
        people = dir.people.filter((p) => p.id !== owner);
        chosen = now.people ?? [];
        everyone = !!now.everyone;
        rights = now.rights ?? {};
      })
      .catch((e) => {
        error = e.message;
        loadFailed = true;
        people = [];
      });
  });

  // By hand rather than bind:group, which drops whoever a search has hidden.
  const pick = (id, on) => (chosen = on ? [...chosen.filter((x) => x !== id), id] : chosen.filter((x) => x !== id));

  const shown = $derived((people ?? []).filter((p) => !query.trim() || `${p.name} ${p.username}`.toLowerCase().includes(query.trim().toLowerCase())));

  async function save(close) {
    busy = true;
    error = '';
    try {
      await onSave({ everyone, people: everyone ? [] : chosen, rights: Object.fromEntries(chosen.map((id) => [id, rightsOf(id)])) });
      saved = true;
      close();
    } catch (e) {
      error = e.message;
    }
    busy = false;
  }
</script>

<Modal {title} onClose={() => onClose(saved)}>
  {#snippet children()}
    <p class="muted">{body}</p>
    {#if people === null}
      <Spinner label={t('shareLoadingPeople')} />
    {:else}
      {#if everyoneToo}
        <label class="person-pick everyone">
          <input type="checkbox" bind:checked={everyone}>
          <span class="avatar-sm" aria-hidden="true"><Icon name="users-three" size={16} /></span>
          <span class="stack"><span>{t('shareFolderEveryone')}</span></span>
        </label>
      {/if}
      {#if !everyone}
        {#if people.length > 6}
          <label class="search"><Icon name="magnifying-glass" size={16} /><input type="search" placeholder={t('shareSearch')} aria-label={t('shareSearch')} bind:value={query}></label>
        {/if}
        {#if people.length}
          <div class="people" role="group" aria-label={t('managePeople')}>
            {#each shown as p (p.id)}
              <div class="person" class:on={chosen.includes(p.id)}>
                <label class="person-pick">
                  <input type="checkbox" checked={chosen.includes(p.id)} onchange={(e) => pick(p.id, e.currentTarget.checked)}>
                  <Avatar name={p.name} id={p.id} picture={p.picture} size={32} />
                  <span class="stack"><span>{p.name}</span><span class="sub">{p.username}</span></span>
                  {#if withRights && chosen.includes(p.id)}<span class="level">{summary(p.id)}</span>{/if}
                </label>
                {#if withRights && chosen.includes(p.id)}
                  <div class="kinds" role="group" aria-label={t('shareRightsOf', { name: p.name })}>
                    {#each KINDS as [bit, label, hint] (bit)}
                      <button type="button" class="kind" class:on={rightsOf(p.id) & bit} aria-pressed={!!(rightsOf(p.id) & bit)} title={hint}
                        onclick={() => flip(p.id, bit)}>{#if rightsOf(p.id) & bit}<Icon name="check" size={14} />{/if}{label}</button>
                    {/each}
                  </div>
                {/if}
              </div>
            {/each}
          </div>
        {:else}
          <p class="muted">{t('shareNobody')}{#if admin && !loadFailed} {t('shareNobodyInvite')}{/if}</p>
        {/if}
      {/if}
    {/if}
    {#if error}<p class="error" role="alert">{error}</p>{/if}
  {/snippet}
  {#snippet footer(close)}
    <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
    <button class="button primary" type="button" disabled={busy || people === null || loadFailed} onclick={() => save(close)}>{t('manageSave')}</button>
  {/snippet}
</Modal>

<style>
  .people { display: flex; flex-direction: column; gap: var(--s1); max-height: 320px; overflow-y: auto; }
  .person.on { background: var(--surface); border-radius: var(--r-md); }
  /* What they may do, in words: not the online green, which is a status. */
  .level { margin-left: auto; font-size: var(--fs-meta); font-weight: 600; color: var(--text-2); }
  /* What each may do: check chips, as the app's, under the name. */
  .kinds { display: flex; gap: var(--s2); padding: 0 var(--s3) 10px 86px; flex-wrap: wrap; }
  .kind { display: inline-flex; align-items: center; gap: 6px; min-height: 32px; padding: 0 12px; border-radius: var(--r-sm); border: 1px solid var(--border-strong);
    background: transparent; color: var(--text-2); font: inherit; font-size: var(--fs-meta); font-weight: 600; cursor: pointer; }
  .kind:hover { background: var(--surface); }
  .kind.on { background: var(--accent-muted); border-color: var(--accent); color: var(--accent); }
  .kind:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .person-pick { display: flex; align-items: center; gap: var(--s3); padding: 10px var(--s3); border-radius: var(--r-md); cursor: pointer; font-size: var(--fs-body); }
  .person-pick:hover { background: var(--surface); }
  .person-pick input { width: 18px; height: 18px; accent-color: var(--accent-fill); }
  .everyone { border-bottom: 1px solid var(--border); border-radius: 0; margin-bottom: var(--s1); }
  .stack { display: flex; flex-direction: column; gap: 3px; min-width: 0; }
  .sub { font-size: var(--fs-meta); color: var(--text-2); }
  .search { display: flex; align-items: center; gap: var(--s2); height: 38px; padding: 0 var(--s3); margin-bottom: 6px; border-radius: var(--r-md);
    border: 1px solid var(--border-strong); background: var(--surface); color: var(--text-3); }
  .search input { flex: 1; min-width: 0; border: 0; outline: 0; background: transparent; color: var(--text); font: inherit; font-size: var(--fs-body); }
</style>
