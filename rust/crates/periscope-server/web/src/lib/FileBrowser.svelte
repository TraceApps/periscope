<!-- A computer's files, with no screen session: list, download, upload, new
     folder, rename and delete, through the server and the computer's agent.
     Only for a computer that lets people in right away. -->
<script>
  import { api } from './api.js';
  import { t } from './i18n.js';
  import { ago } from './time.js';
  import { bytes } from './health.js';
  import { sortRows, nextSort, parseSort, fileIcon, crumbsOf, rowMeta, joinPath } from './file-rows.js';
  import Modal from './Modal.svelte';
  import Icon from './Icon.svelte';
  import MenuButton from './MenuButton.svelte';
  import Spinner from './Spinner.svelte';
  import TransferRow from './TransferRow.svelte';
  import { toast } from './toast.svelte.js';
  import { hasSeparator, overLimit, watchTransfers, folderNames, uploadConflicts, isWindowsPath } from './uploads.js';
  import { onDestroy, untrack } from 'svelte';

  // [base] is where its calls go (under /api): a computer's by default, or a
  // terminal session's files; [openNow] skips the button that opens it.
  // [at]: the folder to open first (a terminal's shell's), else home.
  // [page]: it is the page (a computer's or a host's files), so on a phone it
  // takes the page's whole width, as the app's.
  let { id, name, base = `/devices/${id}/browse`, openNow = false, at = '', page = false } = $props();
  let open = $state(false);
  let path = $state('');
  let entries = $state([]);
  let error = $state('');
  let busy = $state(false);
  // Uploads, a row each, as the app's Transfers: going, done, failed or
  // canceled; Cancel while one runs, Clear once all have ended.
  let transfers = $state([]);
  const settled = (x) => x.state !== 'going' && x.state !== 'waiting';
  // The most one upload may weigh, as the server says with each folder.
  let uploadMost = $state(null);
  let renaming = $state(null);
  let newName = $state('');
  let confirming = $state(null);
  let fileInput = $state(null);

  // A path written the Windows way (C:\Users), told by its shape alone
  // (file-rows.js crumbsOf): joined with backslashes; a backslash in a
  // Linux folder's name is part of the name. Whether names ignore capitals
  // is isWindowsPath's (uploads.js), which also knows /C:/Users, as
  // Windows OpenSSH's SFTP gives it.
  const windows = $derived(crumbsOf(path).sep === '\\');
  const sep = $derived(windows ? '\\' : '/');
  const join = joinPath;
  const parent = $derived.by(() => {
    const trimmed = path.length > 1 ? path.replace(windows ? /[\\/]+$/ : /\/+$/, '') : path;
    const cut = windows ? Math.max(trimmed.lastIndexOf('/'), trimmed.lastIndexOf('\\')) : trimmed.lastIndexOf('/');
    if (cut < 0) return null;
    if (cut === 0) return trimmed.length > 1 ? '/' : null;
    if (windows && cut === 2 && trimmed[1] === ':') return trimmed.slice(0, 3);
    return trimmed.slice(0, cut);
  });
  // The path as steps back to the top (file-rows.js, as the app's and the
  // viewer's): one line that scrolls, the deepest folder in sight.
  const crumbs = $derived(crumbsOf(path).crumbs);
  let crumbLine = $state(null);
  // Longer than its line: the steps scrolled off fade at its left edge.
  let crumbsOver = $state(false);
  $effect(() => {
    void crumbs; void width;
    if (!crumbLine) return;
    crumbLine.scrollLeft = crumbLine.scrollWidth;
    crumbsOver = crumbLine.scrollWidth > crumbLine.clientWidth;
  });

  // The folder's order, kept in this browser: folders first, then by the
  // column chosen (a click on a column's name; on a phone, Sort).
  let sort = $state(parseSort(stored('periscope-files-sort')));
  function stored(key, value) {
    try {
      if (value !== undefined) localStorage.setItem(key, value);
      return localStorage.getItem(key);
    } catch { return null; }
  }
  function sortBy(key) {
    sort = nextSort(sort, key);
    stored('periscope-files-sort', `${sort.key}:${sort.dir}`);
  }
  const rows = $derived(sortRows(entries, sort));
  const SORTS = $derived([['name', t('filesName')], ['size', t('filesSize')], ['modified', t('filesModified')]]);
  // Columns (Name, Size, Modified) where there's room for them, two lines
  // a row on a phone; labeled buttons where there's room for those.
  let width = $state(0);
  const columns = $derived(width >= 420);
  const labeled = $derived(width >= 600);

  // A folder that wouldn't open: said in place of the list with Try
  // Again, as the app says it (the folder shown stays the last that opened).
  let openFailed = $state(null);
  async function load(to) {
    busy = true;
    error = '';
    try {
      const r = await api('GET', `${base}${to ? `?path=${encodeURIComponent(to)}` : ''}`);
      path = r.path;
      entries = r.entries;
      uploadMost = r.upload_most ?? uploadMost;
      openFailed = null;
    } catch (e) {
      openFailed = { to, why: t('filesOpenFailed', { path: to || t('filesHome'), error: e.message }) };
    }
    busy = false;
  }

  // A file saved here, from its row's menu as from its name.
  function download(e) {
    const a = document.createElement('a');
    a.href = `/api${base}/download?path=${encodeURIComponent(join(path, e.name))}`;
    a.download = e.name;
    a.click();
  }

  function start() {
    open = true;
    // A folder that's gone, or can't be read: home instead.
    load(at).then(() => { if (openFailed && at) load(''); });
  }
  $effect(() => { if (openNow && !open) start(); });
  // Opened again at another folder (a terminal's shell moved): there, with
  // the transfers going on as they were.
  let lastAt = untrack(() => at);
  $effect(() => {
    const to = at;
    if (open && to !== lastAt) {
      lastAt = to;
      load(to);
    }
  });

  // Leaving mid-transfer: the page asks first (see uploads.js), and once
  // this is gone what's going stops (the server drops what it half wrote,
  // as with Cancel), never sending on unseen.
  const forget = watchTransfers(() => transfers.some((x) => !settled(x)));
  onDestroy(() => {
    forget();
    for (const x of transfers) {
      if (x.state === 'going') x.stop?.();
      else if (x.state === 'waiting') x.state = 'canceled';
    }
  });

  // In powers of 1024, as the app's formatBytes.
  const size = (n) => (n == null ? '' : bytes(n));
  const when = (at) => (at ? ago(at, false) : '');
  const meta = (e) => rowMeta(e, { bytes, ago: when });

  // The name of a new folder is asked in a row of its own.
  let making = $state(false);
  let madeName = $state('');
  async function makeFolder(e) {
    e.preventDefault();
    const leaf = madeName.trim();
    if (!leaf) return;
    if (hasSeparator(leaf)) { error = t('filesNameNoSlash'); return; }
    if (shownNames().has(leaf)) { error = t('filesNameTaken'); return; }
    if (!(await change({ op: 'mkdir', path: join(path, leaf) }, (error) => t('filesMkdirFailed', { error })))) return;
    making = false;
    madeName = '';
  }

  // The names listed now (Windows folders ignore capitals).
  const shownNames = () => folderNames(entries, isWindowsPath(path));

  // A change asked of the computer; one that fails is said in the app's
  // words ([failed]'s: "Couldn't rename: ..."), as a note that stays a
  // little longer. Whether it went.
  async function change(body, failed) {
    busy = true;
    error = '';
    try {
      await api('POST', `${base}/op`, body);
      await load(path);
      return true;
    } catch (e) {
      toast(failed(e.message), { error: true });
      busy = false;
      return false;
    }
  }

  async function rename(e) {
    e.preventDefault();
    const leaf = newName.trim();
    if (!leaf || leaf === renaming.name) {
      renaming = null;
      return;
    }
    if (hasSeparator(leaf)) { error = t('filesNameNoSlash'); return; }
    // Onto a name that's there: refused here, in the words the computer's
    // agent uses (over SFTP the server would replace a file, or fail with
    // a bare "Failure").
    if (shownNames().takenBy(leaf, renaming.name)) { error = t('filesNameTaken'); return; }
    if (await change({ op: 'rename', from: join(path, renaming.name), to: join(path, leaf) }, (error) => t('filesRenameFailed', { error }))) renaming = null;
  }

  async function remove(entry, close) {
    close();
    if (await change({ op: 'delete', path: join(path, entry.name) }, (error) => t('filesDeleteFailed', { error }))) toast(t('computersHostDeleted', { name: entry.name }));
  }

  // One file into [folder], on its row. Cancel aborts it, and the server
  // tells the computer to drop what it half wrote.
  function sendOne(row, folder) {
    return new Promise((resolve) => {
      row.state = 'going';
      const xhr = new XMLHttpRequest();
      row.stop = () => xhr.abort();
      xhr.open('PUT', `/api${base}/upload?path=${encodeURIComponent(join(folder, row.name))}`);
      xhr.upload.onprogress = (e) => { row.done = e.loaded; };
      xhr.onload = () => {
        if (xhr.status === 200) { row.state = 'done'; row.done = row.total; return resolve(true); }
        // Stopped by the person at the computer (its tray's Stop): said so,
        // as the app's row, not as a failure.
        if (xhr.status === 410) { row.state = 'stopped'; row.why = t('filesStoppedThere'); return resolve(false); }
        row.state = 'failed';
        try { row.why = JSON.parse(xhr.responseText).error; } catch { row.why = t('filesUploadFailed', { error: `${xhr.status}` }); }
        resolve(false);
      };
      xhr.onerror = () => { row.state = 'failed'; row.why = t('sessionUploadBrokeOff'); resolve(false); };
      xhr.onabort = () => { row.state = 'canceled'; resolve(false); };
      xhr.send(row.file);
    });
  }

  function cancel(row) {
    if (row.state === 'going') row.stop?.();
    else if (row.state === 'waiting') row.state = 'canceled';
  }

  // A file that would replace one already in the folder is asked about
  // first, as the app asks: Skip, Keep Both or Replace, with "Do the Same
  // for the Rest" when more follow. Never replaced unasked.
  let conflict = $state(null);
  let asked = 0;
  // Sends are placed one at a time (place, below), so one question is open
  // at most; one still open is answered Skip before another takes its place,
  // never left unanswered with its batch waiting forever.
  const askConflict = (q) => new Promise((done) => { conflict?.done(null); conflict = { ...q, n: ++asked, rest: false, done }; });
  // [n]: the question answered (a dialog closing late never answers the next).
  function answerConflict(n, choice) {
    const c = conflict;
    if (!c || c.n !== n) return;
    conflict = null;
    c.done(choice ? { choice, rest: c.rest } : null);
  }

  // Files waiting their turn: a second pick or drop joins the queue, each
  // going to the folder open when it was picked (as the app and the
  // viewer). One that fails doesn't stop the rest, and one over the
  // server's limit fails before a byte goes.
  let sending = false;
  // One send is placed at a time (a second pick or drop made meanwhile
  // waits its turn): each sees what the one before it put on its way, and
  // only one question is ever open.
  let placing = Promise.resolve();
  function upload(list) {
    const folder = path;
    const files = [...(list ?? [])];
    if (!files.length) return;
    placing = placing.then(() => place(files, folder)).catch(() => {});
  }
  async function place(files, folder) {
    // What's there now (asked again: the list on screen may be old), and
    // what's already on its way there: the same name picked twice is asked
    // about too.
    let there = entries;
    try { there = (await api('GET', `${base}?path=${encodeURIComponent(folder)}`)).entries; } catch { /* the list on screen will do */ }
    const taken = folderNames(there, isWindowsPath(folder));
    for (const x of transfers) if (x.folder === folder && !settled(x)) taken.add(x.name);
    const conflicts = uploadConflicts(askConflict);
    for (const [i, file] of files.entries()) {
      const big = overLimit(file.size, uploadMost);
      const name = big ? file.name : await conflicts.nameFor(file.name, taken, files.slice(i + 1).some((f) => taken.has(f.name)));
      if (name == null) continue;
      transfers.push({
        name, total: file.size, done: 0, state: big ? 'failed' : 'waiting', file, folder,
        why: big ? t('filesUploadTooBig', { size: size(uploadMost) }) : '', stop: null,
      });
      pump();
    }
    if (conflicts.skipped) toast(t('filesSkipped', { count: conflicts.skipped }));
  }
  async function pump() {
    if (sending) return;
    sending = true;
    error = '';
    let sent = 0;
    let first = null;
    for (;;) {
      const row = transfers.find((x) => x.state === 'waiting');
      if (!row) break;
      if (await sendOne(row, row.folder)) {
        first ??= row.name;
        sent++;
      }
    }
    sending = false;
    if (sent === 1) toast(t('filesSentTo', { file: first, host: name }));
    else if (sent > 1) toast(t('fileClipSent', { count: sent }));
    await load(path);
  }

  let dropping = $state(false);
  function dragOver(e) {
    if (!open || ![...(e.dataTransfer?.types ?? [])].includes('Files')) return;
    e.preventDefault();
    dropping = true;
  }
  function drop(e) {
    if (!open) return;
    e.preventDefault();
    dropping = false;
    // Files only: a dropped folder can't be sent as one (an empty file can).
    const items = [...(e.dataTransfer?.items ?? [])];
    const files = items.length
      ? items.filter((it) => it.kind === 'file' && it.webkitGetAsEntry?.()?.isDirectory !== true).map((it) => it.getAsFile()).filter(Boolean)
      : [...(e.dataTransfer?.files ?? [])];
    if (items.some((it) => it.webkitGetAsEntry?.()?.isDirectory)) toast(t('filesFoldersSkipped'));
    upload(files);
  }
</script>

<!-- One surface on a wide screen (the path and buttons along its top, then
     the columns, the rows, and the transfers docked under them); full width
     with no box of its own on a phone, as the app's. -->
<section class="browser" class:dropping class:columns class:phone={!columns} class:bleed={page && !columns} aria-label={t('filesTitle', { host: name })}
  bind:clientWidth={width} ondragover={dragOver} ondragleave={(e) => { if (!e.currentTarget.contains(e.relatedTarget)) dropping = false; }} ondrop={drop}>
  {#if dropping}<div class="drop" aria-hidden="true"><Icon name="upload-simple" size={28} />{t('filesDropHere', { host: name })}</div>{/if}
  {#if !open}
    <div class="intro">
      <p class="muted small">{t('filesBrowseIntro', { name })}</p>
      <div><button class="button small" type="button" onclick={start}><Icon name="folder-open" size={16} />{t('hostCardBrowseFiles')}</button></div>
    </div>
  {:else}
    <div class="top">
      <!-- From the top, as the app's and the viewer's: / then each folder
           (a Windows path from its drive), the folder open last and plain. -->
      <nav class="crumbs" class:over={crumbsOver} aria-label={t('filesFolder')} bind:this={crumbLine}>
        {#each crumbs as c, i (c.to)}
          {#if i > 0 && !(i === 1 && !windows)}<span class="sep" aria-hidden="true">{sep}</span>{/if}
          {#if i === crumbs.length - 1}<span class="here" aria-current="location">{c.label}</span>{:else}<button type="button" class="crumb" onclick={() => load(c.to)}>{c.label}</button>{/if}
        {/each}
      </nav>
      <div class="actions">
        {#if !columns}
          <MenuButton label={t('hostsSort')} icon="sort-ascending" items={SORTS.map(([key, word]) => ({ label: word, checked: sort.key === key, run: () => sortBy(key) }))} />
        {/if}
        <!-- The app's order: Upload, New Folder, Refresh; words where there's room, as the app's. -->
        <button class={labeled ? 'button small' : 'icon'} type="button" title={t('filesUpload')} aria-label={labeled ? null : t('filesUpload')} onclick={() => fileInput.click()} disabled={busy}><Icon name="upload-simple" size={labeled ? 16 : 20} />{#if labeled}{t('filesUpload')}{/if}</button>
        <input bind:this={fileInput} type="file" multiple hidden onchange={(e) => { upload(e.currentTarget.files); e.currentTarget.value = ''; }}>
        <button class={labeled ? 'button small' : 'icon'} type="button" title={t('filesNewFolder')} aria-label={labeled ? null : t('filesNewFolder')} onclick={() => (making = !making)} disabled={busy}><Icon name="folder-plus" size={labeled ? 16 : 20} />{#if labeled}{t('filesNewFolder')}{/if}</button>
        <button class={labeled ? 'button small' : 'icon'} type="button" title={t('filesRefresh')} aria-label={labeled ? null : t('filesRefresh')} onclick={() => load(openFailed?.to ?? path)} disabled={busy}><Icon name="arrow-clockwise" size={labeled ? 16 : 20} />{#if labeled}{t('filesRefresh')}{/if}</button>
      </div>
    </div>
    {#if making}
      <form class="inline" onsubmit={makeFolder}>
        <input aria-label={t('filesFolderName')} placeholder={t('filesFolderNameHint')} bind:value={madeName} maxlength="200" required>
        <button class="button small text" type="button" onclick={() => { making = false; madeName = ''; error = ''; }}>{t('commonCancel')}</button>
        <button class="button primary small">{t('filesCreate')}</button>
      </form>
    {/if}
    {#if error}<p class="error" role="alert">{error}</p>{/if}
    <!-- Refreshing: a thin bar over the list still shown, as the app's. -->
    <div class="loading" class:on={busy && (entries.length > 0 || openFailed)} aria-hidden="true"></div>
    {#if openFailed}
      <div class="failed" role="alert">
        <Icon name="folder-dashed" size={36} />
        <p>{openFailed.why}</p>
        <button class="button small" type="button" onclick={() => load(openFailed.to)} disabled={busy}><Icon name="arrow-counter-clockwise" size={16} />{t('commonTryAgain')}</button>
      </div>
    {:else if busy && !entries.length}
      <div class="first"><Spinner /></div>
    {:else}
    <div class="list" role="table" aria-label={t('filesFolder')} aria-busy={busy}>
      {#if columns}
        <div class="row head" role="row">
          {#each SORTS as [key, word] (key)}
            <span class="cell {key}" role="columnheader" aria-sort={sort.key === key ? (sort.dir === 'asc' ? 'ascending' : 'descending') : 'none'}>
              <button type="button" class:sorted={sort.key === key} onclick={() => sortBy(key)}>{word}{#if sort.key === key}<Icon name={sort.dir === 'asc' ? 'sort-ascending' : 'sort-descending'} size={14} />{/if}</button>
            </span>
          {/each}
          <span class="cell menu" aria-hidden="true"></span>
        </div>
      {/if}
      <!-- Up a level is the list's first row, as the app's and the viewer's. -->
      {#if parent}
        <div class="row up" role="row">
          <button type="button" class="name" role="cell" onclick={() => load(parent)} disabled={busy}><Icon name="arrow-elbow-left-up" size={20} /><span>{t('filesUp')}</span></button>
        </div>
      {/if}
      {#each rows as e (e.name)}
        <div class="row" role="row">
          {#if renaming?.name === e.name}
            <form class="inline grow" onsubmit={rename}>
              <input aria-label={t('filesNewName')} bind:value={newName} maxlength="200" required>
              <button class="button small text" type="button" onclick={() => { renaming = null; error = ''; }}>{t('commonCancel')}</button>
              <button class="button primary small">{t('filesRename')}</button>
            </form>
          {:else}
            {#if e.dir}
              <button type="button" class="name dir" role="cell" onclick={() => load(join(path, e.name))}><Icon name={e.link ? 'folder-star' : 'folder'} size={20} /><span class="text"><span class="label">{e.name}</span>{#if !columns}<span class="meta">{meta(e)}</span>{/if}</span></button>
            {:else}
              <a class="name" role="cell" href="/api{base}/download?path={encodeURIComponent(join(path, e.name))}" download={e.name}><Icon name={fileIcon(e.name)} size={20} /><span class="text"><span class="label">{e.name}</span>{#if !columns}<span class="meta">{meta(e)}</span>{/if}</span></a>
            {/if}
            {#if columns}
              <span class="cell size" role="cell">{e.dir ? '' : size(e.size)}</span>
              <span class="cell modified" role="cell">{when(e.modified)}</span>
            {/if}
            <!-- A row's menu, as the app's: Download and Rename, then Delete apart, in red. -->
            <span class="cell menu" role="cell">
              <MenuButton label={t('filesActionsFor', { name: e.name })} icon="dots-three-vertical" items={[
                ...(e.dir ? [] : [{ label: t('filesDownload'), icon: 'download-simple', run: () => download(e) }]),
                { label: t('filesRename'), icon: 'pencil-simple', run: () => { renaming = e; newName = e.name; error = ''; } },
                '-',
                { label: t('commonDelete'), icon: 'trash', danger: true, run: () => (confirming = e) },
              ]} />
            </span>
          {/if}
        </div>
      {:else}
        <p class="empty">{t('filesEmptyFolder')}</p>
      {/each}
    </div>
    {/if}
    <!-- Transfers, docked under the list (at most 180 px, then they
         scroll), as the app's and the viewer's. -->
    {#if transfers.length}
      <section class="transfers" aria-label={t('filesTransfers')}>
        <div class="transfers-head">
          <h3>{t('filesTransfers')}</h3>
          {#if transfers.every(settled)}<button class="button small text" type="button" onclick={() => (transfers = [])}>{t('commonClear')}</button>{/if}
        </div>
        {#each transfers as x, i (i)}
          <TransferRow name={x.name} state={x.state} done={x.done} total={x.total} why={x.why} onCancel={() => cancel(x)} />
        {/each}
      </section>
    {/if}
  {/if}
</section>

{#if conflict}
  {#key conflict.n}
    <Modal title={t('filesConflictTitle')} onClose={() => answerConflict(conflict?.n, null)}>
      {#snippet children()}
        <p class="muted">{conflict.canReplace ? t('filesConflictBody', { host: name, name: conflict.name, other: conflict.other }) : t('filesConflictBodyFolder', { host: name, name: conflict.name, other: conflict.other })}</p>
        {#if conflict.more}<label class="rest"><input type="checkbox" bind:checked={conflict.rest}>{t('filesConflictRest')}</label>{/if}
      {/snippet}
      {#snippet footer()}
        <button class="button text" type="button" onclick={() => answerConflict(conflict.n, 'skip')}>{t('filesSkip')}</button>
        <button class="button text" type="button" onclick={() => answerConflict(conflict.n, 'keepBoth')}>{t('filesKeepBoth')}</button>
        {#if conflict.canReplace}<button class="button danger" type="button" onclick={() => answerConflict(conflict.n, 'replace')}>{t('filesReplace')}</button>{/if}
      {/snippet}
    </Modal>
  {/key}
{/if}

{#if confirming}
  <Modal title={confirming.dir ? t('filesDeleteFolderTitle') : t('filesDeleteFileTitle')} onClose={() => (confirming = null)}>
    {#snippet children()}
      <p class="muted">{confirming.dir ? t('filesDeleteFolderBody', { name: confirming.name, host: name }) : t('filesDeleteFileBody', { name: confirming.name, host: name })}</p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button danger" type="button" onclick={() => remove(confirming, close)}>{t('commonDelete')}</button>
    {/snippet}
  </Modal>
{/if}

<style>
  /* Wide: one card, the path and buttons along its top. */
  .browser { position: relative; display: flex; flex-direction: column; min-width: 0; }
  .browser.columns { border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); }
  /* A phone: the page's own width, edge to edge, as the app's list. */
  @media (max-width: 760px) { .browser.bleed { margin-inline: calc(-1 * var(--s4)); } }
  .drop { position: absolute; inset: 0; z-index: 3; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 10px;
    border-radius: inherit; background: color-mix(in srgb, var(--surface) 88%, transparent); color: var(--accent); font-weight: 600;
    border: 2px dashed var(--accent); pointer-events: none; }
  .intro { display: flex; flex-direction: column; gap: var(--s3); padding: var(--s5); }
  .top { display: flex; align-items: center; gap: var(--s3); min-height: 56px; padding: var(--s2) var(--s2) var(--s2) var(--s4); border-bottom: 1px solid var(--border); }
  .phone .top { gap: var(--s1); padding: 0 var(--s2) 0 var(--s4); min-height: 52px; }
  .crumbs { display: flex; flex: 1; min-width: 0; align-items: center; overflow-x: auto; scrollbar-width: none; white-space: nowrap;
    font-size: var(--fs-meta); color: var(--text-3); }
  .crumbs.over { mask-image: linear-gradient(to right, transparent, #000 16px); }
  .crumbs::-webkit-scrollbar { display: none; }
  .crumb { flex: none; background: none; border: 0; padding: 4px 3px; border-radius: 4px; color: inherit; font: inherit; cursor: pointer; }
  .crumb:hover { color: var(--text); background: var(--high); }
  .crumb:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .sep { flex: none; padding: 0 1px; opacity: 0.7; }
  .here { flex: none; padding: 4px 3px; color: var(--text); font-weight: 500; }
  .actions { flex: none; display: flex; align-items: center; gap: var(--s2); }
  .phone .actions { gap: 0; }
  .icon { display: inline-flex; align-items: center; justify-content: center; width: 40px; height: 40px; padding: 0; border: 0; border-radius: var(--r-sm);
    background: transparent; color: var(--text-2); cursor: pointer; }
  .icon:hover:not(:disabled) { background: var(--high); color: var(--text); }
  .icon:disabled { opacity: 0.5; cursor: default; }
  .actions :global(.wrap > .icon) { width: 40px; height: 40px; color: var(--text-2); }
  .inline { display: flex; gap: var(--s2); align-items: center; flex-wrap: wrap; padding: var(--s2) var(--s4); border-bottom: 1px solid var(--border); }
  .inline.grow { flex: 1; min-width: 0; padding: 0; border: 0; }
  .inline input { flex: 1; min-width: 140px; height: 34px; padding: 0 10px; border-radius: var(--r-sm); border: 1px solid var(--border); background: var(--field); color: var(--text); font-size: var(--fs-body); }
  .inline input:focus { outline: 2px solid transparent; border-color: var(--accent); box-shadow: inset 0 0 0 0.5px var(--accent); }
  .error { margin: 0; padding: var(--s2) var(--s4); }
  /* Refreshing: a thin bar along the top of the list, as the app's. */
  .loading { height: 2px; margin-bottom: -2px; position: relative; z-index: 1; overflow: hidden; }
  .loading.on::after { content: ''; position: absolute; inset: 0; width: 40%; background: var(--accent-fill); animation: slide 1.1s ease-in-out infinite; }
  @keyframes slide { from { transform: translateX(-100%); } to { transform: translateX(250%); } }
  @media (prefers-reduced-motion: reduce) { .loading.on::after { animation: none; width: 100%; opacity: 0.5; } }
  .first { display: grid; place-items: center; padding: var(--s7) 0; }
  .list { display: flex; flex-direction: column; min-width: 0; }
  .row { display: flex; align-items: center; gap: var(--s3); min-height: 44px; padding: 0 var(--s1) 0 var(--s4); border-bottom: 1px solid var(--border); min-width: 0; }
  .row:last-child { border-bottom: 0; }
  .row:not(.head):hover { background: color-mix(in srgb, var(--high) 60%, transparent); }
  .phone .row { min-height: 60px; }
  .phone .row.up { min-height: 52px; }
  .head { min-height: 36px; font-size: var(--fs-meta); color: var(--text-3); }
  .head .cell button { display: inline-flex; align-items: center; gap: 4px; padding: 4px 0; border: 0; background: none; color: inherit; font: inherit; font-weight: 600; cursor: pointer; }
  .head .cell button:hover, .head .cell button.sorted { color: var(--text); }
  .head .cell.name { flex: 1; min-width: 0; padding-left: 32px; }
  .head .cell.size button { margin-left: auto; }
  .cell { flex: none; font-size: var(--fs-meta); color: var(--text-3); font-variant-numeric: tabular-nums; white-space: nowrap; }
  .cell.size { width: 88px; text-align: right; display: flex; justify-content: flex-end; }
  .cell.modified { width: 120px; }
  .cell.menu { width: 40px; display: flex; justify-content: center; }
  .name { flex: 1 1 0; min-width: 0; display: flex; align-items: center; gap: var(--s3); align-self: stretch; padding: 0; border: 0; background: none;
    color: var(--text); text-decoration: none; font: inherit; font-size: var(--fs-body); font-weight: 400; text-align: left; cursor: pointer; }
  .name :global(svg) { flex: none; color: var(--text-2); }
  .dir :global(svg) { color: var(--accent); }
  .up .name { color: var(--text-2); }
  .up .name :global(svg) { color: var(--text-2); }
  a.name:hover .label, .dir:hover .label { color: var(--accent); }
  .name:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; border-radius: var(--r-sm); }
  .text { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
  .label, .meta { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .meta { font-size: var(--fs-meta); color: var(--text-3); font-variant-numeric: tabular-nums; }
  .empty { margin: 0; padding: var(--s7) var(--s5); text-align: center; color: var(--text-2); }
  .failed { display: flex; flex-direction: column; align-items: center; gap: var(--s3); padding: var(--s7) var(--s5); text-align: center; color: var(--text-3); }
  .failed p { margin: 0; max-width: 520px; color: var(--text-2); overflow-wrap: anywhere; }
  .transfers { position: sticky; bottom: 0; z-index: 2; max-height: 180px; overflow-y: auto; display: flex; flex-direction: column; gap: 2px;
    padding: var(--s2) var(--s2) var(--s2) var(--s4); border-top: 1px solid var(--border-strong); background: var(--surface);
    border-radius: 0 0 var(--r-md) var(--r-md); }
  .phone .transfers { border-radius: 0; }
  /* Above a phone's tab bar, where there is one. */
  @media (max-width: 760px) { :global(.shell:not(.immersive):has(.items a + a)) .bleed .transfers { bottom: calc(69px + env(safe-area-inset-bottom)); } }
  .transfers-head { display: flex; align-items: center; justify-content: space-between; min-height: 32px; }
  .transfers h3 { margin: 0; font-size: var(--fs-body); font-weight: 600; }
  .rest { display: flex; align-items: center; gap: var(--s2); margin-top: var(--s3); font-size: var(--fs-body); cursor: pointer; }
  .small { font-size: var(--fs-meta); }
  .button.small { height: 34px; padding: 0 var(--s3); font-size: var(--fs-meta); white-space: nowrap; }
  /* A finger's worth on a touch screen. */
  @media (pointer: coarse) {
    .crumbs .crumb { min-height: var(--min-tap); min-width: var(--min-tap); display: inline-flex; align-items: center; justify-content: center; }
    .crumbs .here { min-height: var(--min-tap); display: inline-flex; align-items: center; }
    .icon, .actions :global(.wrap > .icon) { width: var(--min-tap); height: var(--min-tap); }
  }
</style>
