<!-- A computer's files, with no screen session: list, download, upload, new
     folder, rename and delete, through the server and the computer's agent.
     Only for a computer that lets people in right away. -->
<script>
  import { api } from './api.js';
  import { t } from './i18n.js';
  import { ago } from './time.js';
  import { bytes } from './health.js';
  import Modal from './Modal.svelte';
  import Icon from './Icon.svelte';
  import MenuButton from './MenuButton.svelte';
  import Spinner from './Spinner.svelte';
  import { toast } from './toast.svelte.js';
  import { hasSeparator, overLimit, watchTransfers, folderNames, uploadConflicts, isWindowsPath } from './uploads.js';
  import { onDestroy, untrack } from 'svelte';

  // [base] is where its calls go (under /api): a computer's by default, or a
  // terminal session's files; [openNow] skips the button that opens it.
  // [at]: the folder to open first (a terminal's shell's), else home.
  let { id, name, base = `/devices/${id}/browse`, openNow = false, at = '' } = $props();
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

  // A path written the Windows way (C:\Users): joined with backslashes.
  // Whether names ignore capitals is isWindowsPath's (uploads.js), which
  // also knows /C:/Users, as Windows OpenSSH's SFTP gives it.
  const windows = $derived(/^[A-Za-z]:|\\/.test(path));
  const sep = $derived(windows ? '\\' : '/');
  const join = (dir, leaf) => (dir.endsWith(sep) ? dir + leaf : dir + sep + leaf);
  const parent = $derived.by(() => {
    const trimmed = path.length > 1 ? path.replace(/[\\/]+$/, '') : path;
    const cut = Math.max(trimmed.lastIndexOf('/'), trimmed.lastIndexOf('\\'));
    if (cut < 0) return null;
    if (cut === 0) return trimmed.length > 1 ? '/' : null;
    if (windows && cut === 2 && trimmed[1] === ':') return trimmed.slice(0, 3);
    return trimmed.slice(0, cut);
  });
  const crumbs = $derived.by(() => {
    const parts = path.split(/[\\/]+/).filter(Boolean);
    const out = [];
    let acc = windows ? '' : '/';
    for (const [i, p] of parts.entries()) {
      acc = i === 0 && windows ? `${p}\\` : join(acc, p);
      out.push({ label: p, to: acc });
    }
    return out;
  });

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

  // A file's icon by its kind, as the app's file list draws it.
  const KINDS = [
    [['png', 'jpg', 'jpeg', 'gif', 'webp', 'svg'], 'file-image'],
    [['mp4', 'mkv', 'mov', 'webm'], 'file-video'],
    [['mp3', 'flac', 'ogg', 'wav', 'm4a'], 'music-note'],
    [['zip', 'gz', 'xz', 'zst', 'tar', '7z'], 'file-zip'],
    [['sh', 'py', 'rs', 'dart', 'js', 'ts', 'c', 'go'], 'code'],
    [['pdf'], 'file-pdf'],
  ];
  function fileIcon(name) {
    const ext = name.includes('.') ? name.split('.').pop().toLowerCase() : '';
    return KINDS.find(([exts]) => exts.includes(ext))?.[1] ?? 'file';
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

  // The name of a new folder is asked in a row of its own.
  let making = $state(false);
  let madeName = $state('');
  async function makeFolder(e) {
    e.preventDefault();
    const leaf = madeName.trim();
    if (!leaf) return;
    if (hasSeparator(leaf)) { error = t('filesNameNoSlash'); return; }
    if (shownNames().has(leaf)) { error = t('filesNameTaken'); return; }
    await change({ op: 'mkdir', path: join(path, leaf) });
    making = false;
    madeName = '';
  }

  // The names listed now (Windows folders ignore capitals).
  const shownNames = () => folderNames(entries, isWindowsPath(path));

  async function change(body) {
    busy = true;
    error = '';
    try {
      await api('POST', `${base}/op`, body);
      await load(path);
    } catch (e) {
      error = e.message;
      busy = false;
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
    await change({ op: 'rename', from: join(path, renaming.name), to: join(path, leaf) });
    renaming = null;
  }

  async function remove(entry, close) {
    close();
    await change({ op: 'delete', path: join(path, entry.name) });
    if (!error) toast(t('computersHostDeleted', { name: entry.name }));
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

<section class="card" class:dropping aria-labelledby="files-title" ondragover={dragOver} ondragleave={(e) => { if (!e.currentTarget.contains(e.relatedTarget)) dropping = false; }} ondrop={drop}>
  {#if dropping}<div class="drop" aria-hidden="true"><Icon name="upload-simple" size={28} />{t('filesDropHere', { host: name })}</div>{/if}
  <h2 id="files-title">{t('navFiles')}</h2>
  {#if !open}
    <p class="muted small">{t('filesBrowseIntro', { name })}</p>
    <div><button class="button small" type="button" onclick={start}><Icon name="folder-open" size={16} />{t('hostCardBrowseFiles')}</button></div>
  {:else}
    <nav class="crumbs" aria-label={t('filesFolder')}>
      <!-- From the top, as the app's and the viewer's: / then each folder
           (a "Home" first read as the start of the path: "Home / home"). -->
      {#if !windows}<button type="button" class="link" onclick={() => load('/')}>/</button>{/if}
      {#each crumbs as c, i (c.to)}{#if i > 0}<span aria-hidden="true">{sep}</span>{/if}<button type="button" class="link" onclick={() => load(c.to)}>{c.label}</button>{/each}
    </nav>
    <div class="bar">
      {#if parent}<button class="button small" type="button" onclick={() => load(parent)} disabled={busy}><Icon name="arrow-elbow-left-up" size={16} />{t('filesUp')}</button>{/if}
      <!-- The app's order: Upload, New Folder, Refresh. -->
      <button class="button small" type="button" onclick={() => fileInput.click()} disabled={busy}><Icon name="upload-simple" size={16} />{t('filesUpload')}</button>
      <input bind:this={fileInput} type="file" multiple hidden onchange={(e) => { upload(e.currentTarget.files); e.currentTarget.value = ''; }}>
      <button class="button small" type="button" onclick={() => (making = !making)} disabled={busy}><Icon name="folder-plus" size={16} />{t('filesNewFolder')}</button>
      <button class="button small" type="button" onclick={() => load(path)} disabled={busy}><Icon name="arrow-clockwise" size={16} />{t('filesRefresh')}</button>
    </div>
    {#if making}
      <form class="inline" onsubmit={makeFolder}>
        <input aria-label={t('filesFolderName')} placeholder={t('filesFolderNameHint')} bind:value={madeName} maxlength="200" required>
        <button class="button small text" type="button" onclick={() => { making = false; madeName = ''; }}>{t('commonCancel')}</button>
        <button class="button primary small">{t('filesCreate')}</button>
      </form>
    {/if}
    {#if transfers.length}
      <section class="transfers" aria-label={t('filesTransfers')}>
        <div class="transfers-head">
          <h3>{t('filesTransfers')}</h3>
          {#if transfers.every(settled)}<button class="button small text" type="button" onclick={() => (transfers = [])}>{t('commonClear')}</button>{/if}
        </div>
        {#each transfers as x, i (i)}
          <div class="transfer {x.state}" title={x.why || null}>
            <Icon name={x.state === 'failed' ? 'warning-circle' : x.state === 'canceled' || x.state === 'stopped' ? 'x-circle' : x.state === 'done' ? 'check-circle' : 'upload-simple'} size={18} />
            <div class="what">
              <span class="name">{x.name}</span>
              <div class="meter" aria-hidden="true"><span style="width: {x.total ? Math.min(1, x.done / x.total) * 100 : (x.state === 'done' ? 100 : 0)}%"></span></div>
            </div>
            <span class="amount">{x.state === 'failed' ? t('filesFailed') : x.state === 'canceled' ? t('filesCanceled') : x.state === 'stopped' ? t('filesStopped') : x.state === 'waiting' ? t('filesWaiting') : size(x.done)}</span>
            {#if !settled(x)}
              <button class="icon-button" type="button" title={t('filesCancelTransfer', { name: x.name })} aria-label={t('filesCancelTransfer', { name: x.name })} onclick={() => cancel(x)}><Icon name="x" size={16} /></button>
            {/if}
          </div>
        {/each}
      </section>
    {/if}
    {#if error}<p class="error" role="alert">{error}</p>{/if}
    {#if openFailed}
      <div class="failed" role="alert">
        <Icon name="folder-dashed" size={36} />
        <p>{openFailed.why}</p>
        <button class="button small" type="button" onclick={() => load(openFailed.to)} disabled={busy}><Icon name="arrow-counter-clockwise" size={16} />{t('commonTryAgain')}</button>
      </div>
    {:else}
    <ul class="list">
      {#each entries as e (e.name)}
        <li>
          {#if renaming?.name === e.name}
            <form class="inline grow" onsubmit={rename}>
              <input aria-label={t('filesNewName')} bind:value={newName} maxlength="200" required>
              <button class="button small text" type="button" onclick={() => (renaming = null)}>{t('commonCancel')}</button>
              <button class="button primary small">{t('filesRename')}</button>
            </form>
          {:else}
            {#if e.dir}
              <button type="button" class="name dir" onclick={() => load(join(path, e.name))}><Icon name="folder" size={16} /><span>{e.name}</span></button>
            {:else}
              <a class="name" href="/api{base}/download?path={encodeURIComponent(join(path, e.name))}" download={e.name}><Icon name={fileIcon(e.name)} size={16} /><span>{e.name}</span></a>
            {/if}
            <span class="meta muted small">{e.dir ? '' : size(e.size)}{e.modified ? ` ${e.dir ? '' : '· '}${ago(e.modified, false)}` : ''}</span>
            <!-- A row's menu, as the app's: Rename, then Delete apart, in red. -->
            <MenuButton label={t('filesActionsFor', { name: e.name })} icon="dots-three-vertical" items={[
              ...(e.dir ? [] : [{ label: t('filesDownload'), icon: 'download-simple', run: () => download(e) }]),
              { label: t('filesRename'), icon: 'pencil-simple', run: () => { renaming = e; newName = e.name; } },
              '-',
              { label: t('commonDelete'), icon: 'trash', danger: true, run: () => (confirming = e) },
            ]} />
          {/if}
        </li>
      {:else}
        <li class="muted">{#if busy}<Spinner small />{:else}{t('filesEmptyFolder')}{/if}</li>
      {/each}
    </ul>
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
        <button class="button" type="button" onclick={() => answerConflict(conflict.n, 'keepBoth')}>{t('filesKeepBoth')}</button>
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
  .card { display: flex; flex-direction: column; gap: var(--s3); padding: var(--s5); border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); min-width: 0; position: relative; }
  .card.dropping { border-color: var(--accent); }
  .drop { position: absolute; inset: 0; z-index: 2; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 10px;
    border-radius: inherit; background: color-mix(in srgb, var(--surface) 88%, transparent); color: var(--accent); font-weight: 600;
    border: 2px dashed var(--accent); pointer-events: none; }
  h2 { margin: 0; font-size: var(--fs-caption); font-weight: 600; color: var(--text-3); }
  /* A finger's worth on a touch screen: the path's folders, and a row's
     name the row's full height. */
  @media (pointer: coarse) {
    .crumbs .link { min-height: var(--min-tap); min-width: var(--min-tap); }
    .list li { padding-block: 0; }
    .list .name { min-height: var(--min-tap); }
  }
  .crumbs { display: flex; flex-wrap: wrap; align-items: center; gap: var(--s1); font-size: var(--fs-body); color: var(--text-3); }
  .link { background: none; border: 0; padding: 2px var(--s1); color: var(--accent); font: inherit; cursor: pointer; border-radius: 4px; }
  .bar { display: flex; flex-wrap: wrap; gap: var(--s2); }
  .inline { display: flex; gap: var(--s2); align-items: center; flex-wrap: wrap; }
  .inline.grow { flex: 1; min-width: 0; }
  .inline input { flex: 1; min-width: 140px; height: 34px; padding: 0 10px; border-radius: var(--r-sm); border: 1px solid var(--border); background: var(--field); color: var(--text); font-size: var(--fs-body); }
  .inline input:focus { outline: 2px solid transparent; border-color: var(--accent); box-shadow: inset 0 0 0 0.5px var(--accent); }
  .list { margin: 0; padding: 0; list-style: none; border: 1px solid var(--border); border-radius: var(--r-md); max-height: 460px; overflow: auto; }
  /* One line a row, on a phone too: the name takes what's left (most of
     it), the size and time give way first, and the menu stays at the end
     (it sat alone on a second line). */
  .list li { display: flex; align-items: center; gap: var(--s3); padding: var(--s2) var(--s3); border-bottom: 1px solid var(--border); min-width: 0; }
  .list li:last-child { border-bottom: 0; }
  .name { flex: 1 1 0; min-width: 45%; display: inline-flex; align-items: center; gap: var(--s2); color: var(--text); text-decoration: none; font-size: var(--fs-body); text-align: left; }
  .name span { min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .name :global(svg) { flex: none; color: var(--text-3); }
  a.name:hover, .dir:hover { color: var(--accent); }
  .dir { background: none; border: 0; padding: 0; font: inherit; font-weight: 600; cursor: pointer; }
  .meta { flex: 0 1 auto; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .transfers { display: flex; flex-direction: column; gap: var(--s1); padding-top: var(--s2); border-top: 1px solid var(--border); }
  .transfers-head { display: flex; align-items: center; justify-content: space-between; }
  .transfers h3 { margin: 0; font-size: var(--fs-body); }
  .transfer { display: flex; align-items: center; gap: var(--s2); color: var(--accent); }
  .transfer.done { color: var(--online); }
  .transfer.failed { color: var(--danger); }
  .transfer.canceled, .transfer.stopped { color: var(--text-3); }
  .transfer .what { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: 2px; color: var(--text); }
  /* Not the file list's .name (a 200px flex basis, which in this column
     made each row 200px tall). */
  .transfer .name { flex: none; display: block; font-size: var(--fs-meta); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .transfer .meter { height: 3px; }
  .transfer .amount { font-family: var(--mono); font-size: 12px; font-variant-numeric: tabular-nums; color: var(--text-3); }
  .icon-button { display: inline-flex; padding: var(--s1); border: 0; border-radius: var(--r-sm); background: none; color: var(--text-2); cursor: pointer; }
  .icon-button:hover { background: var(--high); }
  .failed { display: flex; flex-direction: column; align-items: center; gap: var(--s3); padding: var(--s5); text-align: center; color: var(--text-3); }
  .failed p { margin: 0; color: var(--text-2); }
  .meter { height: 6px; border-radius: 3px; background: var(--high); overflow: hidden; }
  .meter span { display: block; height: 100%; background: var(--accent-fill); }
  .rest { display: flex; align-items: center; gap: var(--s2); margin-top: var(--s3); font-size: var(--fs-body); cursor: pointer; }
  .small { font-size: var(--fs-meta); }
  .button.small { height: 30px; padding: 0 var(--s3); font-size: var(--fs-meta); white-space: nowrap; }
</style>
