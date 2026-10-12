<!-- Import Hosts, as the app's: files read here in the browser (.rdp files,
     Remmina profiles, an SSH config, a Periscope host list), what they hold
     shown to pick from, and the picked ones saved as your hosts. Ones already
     in your hosts (the same protocol, address, port and username) are left
     out. Nothing is sent anywhere but as the hosts you import. -->
<script>
  import { api } from './api.js';
  import { t } from './i18n.js';
  import Modal from './Modal.svelte';
  import Icon from './Icon.svelte';
  import { toast } from './toast.svelte.js';
  import { decodeText, markDuplicates, readImport } from './host-import.js';

  // saved: your hosts, to tell what's there already. onClose(imported count).
  let { saved, onClose } = $props();
  // pick, nothing or preview.
  let step = $state('pick');
  let items = $state([]);
  let busy = $state(false);
  let done = $state(0);
  let fileInput;
  const names = { ssh: 'SSH', rdp: 'RDP', vnc: 'VNC' };
  const ports = { ssh: 22, rdp: 3389, vnc: 5900 };

  const readBytes = (file) =>
    new Promise((ok, fail) => {
      const r = new FileReader();
      r.onload = () => ok(new Uint8Array(r.result));
      r.onerror = () => fail(new Error(t('hostImportReadFailed', { name: file.name })));
      r.readAsArrayBuffer(file);
    });

  async function choose(files) {
    const found = [];
    for (const file of files ?? []) {
      // Far more than any of these files is.
      if (file.size > 2_000_000) continue;
      try {
        const result = readImport(decodeText(await readBytes(file)), file.name);
        if (result) found.push(...result.hosts);
      } catch (e) {
        toast(e.message, { error: true });
      }
    }
    if (!found.length) {
      step = 'nothing';
      return;
    }
    items = markDuplicates(found, saved).map((x) => ({ ...x, picked: !x.duplicate, error: '', done: false }));
    step = 'preview';
  }

  const picked = $derived(items.filter((x) => x.picked && !x.done));
  const dupes = $derived(items.filter((x) => x.duplicate).length);
  const choosable = $derived(items.filter((x) => !x.duplicate && !x.done));
  const allPicked = $derived(choosable.length > 0 && choosable.every((x) => x.picked));

  async function run(close) {
    busy = true;
    for (const it of picked) {
      try {
        await api('POST', '/hosts', it.host);
        it.done = true;
        it.error = '';
        done++;
      } catch (e) {
        it.error = e.message;
      }
    }
    busy = false;
    if (!items.some((x) => x.picked && !x.done)) {
      toast(t('importDone', { count: done }));
      close();
    }
  }

  const where = (h) => `${names[h.protocol]} · ${h.username ? `${h.username}@` : ''}${h.address}${h.port !== ports[h.protocol] ? `:${h.port}` : ''}${h.group ? ` · ${h.group}` : ''}`;
</script>

<input class="hidden-file" type="file" multiple bind:this={fileInput} tabindex="-1" aria-hidden="true"
  onchange={(e) => { const f = [...(e.currentTarget.files ?? [])]; e.currentTarget.value = ''; choose(f); }}>

<Modal title={step === 'nothing' ? t('importNothingTitle') : t('importTitle')} onClose={() => onClose(done)}>
  {#snippet children()}
    {#if step === 'pick'}
      <p class="muted">{t('hostImportPickBody')}</p>
    {:else if step === 'nothing'}
      <p class="muted">{t('hostImportNothingBody')}</p>
    {:else}
      <p class="muted">{t('importFound', { count: items.length })}{dupes ? ` ${t('hostImportDuplicates', { count: dupes })}` : ''} {t('hostImportNoPasswords')}</p>
      {#if choosable.length > 1}
        <label class="check all"><input type="checkbox" checked={allPicked} onchange={(e) => { for (const x of choosable) x.picked = e.currentTarget.checked; }}> {t('hostsSelectAll')}</label>
      {/if}
      <ul class="found">
        {#each items as it, i (i)}
          <li class:off={it.duplicate}>
            <label class="check">
              <input type="checkbox" bind:checked={it.picked} disabled={it.duplicate || it.done || busy}>
              <span class="stack">
                <b>{it.host.label}</b>
                <span class="muted small">{where(it.host)}</span>
                {#if it.duplicate}<span class="tag-pill">{t('importAlready')}</span>{/if}
                {#if it.done}<span class="tag-pill accent">{t('hostImportImported')}</span>{/if}
                {#if it.error}<span class="error small" role="alert">{it.error}</span>{/if}
              </span>
            </label>
          </li>
        {/each}
      </ul>
    {/if}
  {/snippet}
  {#snippet footer(close)}
    <button class="button text" type="button" onclick={close}>{done ? t('commonClose') : t('commonCancel')}</button>
    {#if step === 'preview'}
      <button class="button primary" type="button" disabled={busy || !picked.length} onclick={() => run(close)}>
        {busy ? t('hostImportImporting') : t('importAction', { count: picked.length })}
      </button>
    {:else}
      <button class="button primary" type="button" onclick={() => fileInput?.click()}><Icon name="file-arrow-up" size={18} />{step === 'nothing' ? t('hostImportChooseOther') : t('hostImportChoose')}</button>
    {/if}
  {/snippet}
</Modal>

<style>
  .hidden-file { display: none; }
  .found { margin: 0; padding: 0; list-style: none; max-height: min(50vh, 420px); overflow: auto; border: 1px solid var(--border); border-radius: var(--r-md); }
  .found li { padding: 10px var(--s3); border-bottom: 1px solid var(--border); }
  .found li:last-child { border-bottom: 0; }
  .found li.off { opacity: 0.7; }
  .check { display: flex; gap: 10px; align-items: flex-start; font-size: var(--fs-body); cursor: pointer; }
  .check input { margin-top: 3px; accent-color: var(--accent); }
  .all { align-items: center; }
  .all input { margin-top: 0; }
  .stack { display: flex; flex-direction: column; align-items: flex-start; gap: 3px; min-width: 0; overflow-wrap: anywhere; }
  .small { font-size: var(--fs-meta); }
  .error.small { margin: 0; }
</style>
