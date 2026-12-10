<!-- A saved host, added or edited: the same choices as the app's host
     editor. The server makes the connection, so the address is one it can
     reach; passwords and keys are typed each time and never kept. Quick
     Connect opens a machine without keeping it. -->
<script>
  import { fingerprint } from './fingerprint.js';
  import Select from './Select.svelte';
  import { t } from './i18n.js';
  import { cleanTagsAll, MAX_TAGS } from './tags.js';
  import { guardLeaving } from './leave-guard.js';
  import { pastedAddress } from './pasted-address.js';
  import { untrack } from 'svelte';
  import { api } from './api.js';
  import Modal from './Modal.svelte';
  import Icon from './Icon.svelte';
  import DisplayOptions from './DisplayOptions.svelte';
  import { toast } from './toast.svelte.js';
  import { loadRouters, saveRouters, handoff } from './wake-routers.js';

  // host: what to edit (a new one is blank()); hosts: every saved host, for
  // groups and Wake Through; router: a new router, sent from Account.
  // onClose(id): the saved host's id, or null; onOpen(host): Quick Connect.
  // onStale: saving was refused because it changed elsewhere; the list
  // fetches the newer copy.
  // onAddAgent: Add Computer, for this machine (the agent tip's Add Agent).
  // onDelete(host): Delete Host, for the list to ask its question (the
  // card menu's); the editor stays under it until the host is gone.
  let { host, hosts = [], user, router = false, onClose, onOpen, onStale = () => {}, onAddAgent = null, onDelete = null } = $props();

  // One of your own RDP or VNC computers: what Periscope Agent would add,
  // until dismissed in this browser (as the app's editor, per device).
  const TIP_KEY = 'periscope.agentTipDismissed';
  let tipDismissed = $state((() => { try { return localStorage.getItem(TIP_KEY) === '1'; } catch { return false; } })());
  function dismissTip() {
    tipDismissed = true;
    try { localStorage.setItem(TIP_KEY, '1'); } catch { /* this visit only */ }
  }

  const defaults = { ssh: 22, sftp: 22, vnc: 5900, rdp: 3389 };
  // SSH, or SSH opened at its files: the same sign-in and key.
  const overSsh = (p) => p === 'ssh' || p === 'sftp';
  // A copy to edit, taken as it opens: what it was opened with stays put.
  let editing = $state(untrack(() => ({ ...host, options: { ...(host.options ?? {}) }, tagText: (host.options?.tags ?? []).join(', '), shared_with: [...(host.shared_with ?? [])] })));
  let error = $state('');
  let busy = $state(false);
  let forgetting = $state(false);

  // What the form held as it opened: closing with anything else asks first
  // (the X, Escape, Cancel, Back and going to another page; the app's
  // editor does the same). The form's own fields only: what a save or
  // Forget Key changes behind them (its edit time, the trusted key) is
  // nothing unsaved.
  const snapshot = () => JSON.stringify([editing.label ?? '', editing.protocol, editing.address ?? '', String(editing.port ?? ''), editing.username ?? '',
    editing.group ?? '', editing.auth ?? '', editing.options ?? {}, cleanTagsAll((editing.tagText ?? '').split(',')).join(', ')]);
  const opened = snapshot();
  let leaving = false;
  let discarding = $state(false);
  const held = () => !leaving && snapshot() !== opened;
  // Going elsewhere in the console meanwhile (Back, the command bar, the
  // menu): asked here first, and gone on with once discarded.
  let thenGo = null;
  $effect(() => guardLeaving({ held, ask: (go) => { thenGo = go; discarding = true; } }));

  // Pasted whole ("jay@desk.lan:2222", "ssh://desk.lan"): into its fields
  // at once; typed, when the field is left (the app's editor does the same).
  let addressWas = untrack(() => editing.address ?? '');
  function splitAddress() {
    const got = pastedAddress(editing.address);
    if (!got) return;
    const { target } = got;
    // The kind only when it was spelled out; a port alone doesn't pick it.
    if (got.named && target.protocol && target.protocol !== editing.protocol) {
      editing.protocol = target.protocol;
      protocolChanged();
    }
    editing.address = target.address;
    addressWas = target.address;
    if (target.port !== null) editing.port = target.port;
    if (target.username !== null) editing.username = target.username;
  }
  function addressInput() {
    const now = editing.address ?? '';
    const pasted = now.length - addressWas.length > 1;
    addressWas = now;
    if (pasted) splitAddress();
  }

  // More tags than a host can have: said, not cut short.
  function tooManyTags() {
    if (cleanTagsAll((editing.tagText ?? '').split(',')).length <= MAX_TAGS) return false;
    error = t('hostTagsTooMany', { count: MAX_TAGS });
    return true;
  }

  function protocolChanged() {
    // The port follows the protocol while it's still one of the usual ones.
    if (Object.values(defaults).includes(Number(editing.port))) editing.port = defaults[editing.protocol];
  }

  // The MAC address in the one spelling the app keeps, or null if it isn't one.
  const macOf = (text) => {
    const hex = (text ?? '').replace(/[^0-9a-f]/gi, '').toLowerCase();
    return hex.length === 12 ? hex.match(/../g).join(':') : null;
  };
  // What's saved with the host: the picture and connection choices for a
  // desktop (an SSH host has none), and the wake address, favorite, notes, tags.
  const DESKTOP_ONLY = ['quality', 'size', 'scale', 'layout', 'wallpaper', 'animations', 'visual_styles', 'font_smoothing', 'gateway', 'gateway_user', 'sound', 'drive', 'view_only'];
  function cleanOptions() {
    const o = { ...(editing.options ?? {}) };
    if (overSsh(editing.protocol)) for (const k of DESKTOP_ONLY) delete o[k];
    if (editing.mine === false) return o;
    const mac = macOf(editing.options?.mac);
    if (mac) o.mac = mac; else { delete o.mac; delete o.wake_via; }
    if (o.favorite !== true) delete o.favorite;
    if (!(o.notes ?? '').trim()) delete o.notes; else o.notes = o.notes.trim().slice(0, 1000);
    // As a computer's tags are kept (tags.js): "Home Lab" is home-lab here,
    // in the app and on the server alike.
    const tags = cleanTagsAll((editing.tagText ?? '').split(','));
    if (tags.length) o.tags = tags; else delete o.tags;
    return o;
  }

  // Quick Connect opens a machine without keeping it: the server holds it for an hour (out of
  // the lists and the app's hosts), enough to open it, reconnect, and trust its key.
  async function quickConnect(close) {
    splitAddress();
    if (tooManyTags()) return;
    const address = (editing.address ?? '').trim();
    if (!address) {
      error = t('hostEditorAddressNeeded');
      return;
    }
    if (editing.options?.mac && !macOf(editing.options.mac)) {
      error = t('editorMacInvalid');
      return;
    }
    busy = true;
    error = '';
    try {
      const body = { label: (editing.label ?? '').trim() || address, protocol: editing.protocol, address, port: Number(editing.port) || defaults[editing.protocol], username: editing.username, group: '', auth: editing.protocol === 'rdp' ? (editing.auth || 'auto') : 'auto', options: cleanOptions(), temporary: true };
      const { id } = await api('POST', '/hosts', body);
      leaving = true;
      close(true);
      onOpen({ ...body, id, mine: true });
    } catch (e) {
      error = e.message;
    }
    busy = false;
  }

  async function save() {
    splitAddress();
    if (tooManyTags()) return;
    if (editing.options?.mac && !macOf(editing.options.mac)) {
      error = t('editorMacInvalid');
      return;
    }
    busy = true;
    error = '';
    try {
      const body = { label: editing.label, protocol: editing.protocol, address: editing.address, port: Number(editing.port) || defaults[editing.protocol], username: editing.username, group: editing.group ?? '', auth: editing.protocol === 'rdp' ? (editing.auth || 'auto') : 'auto', options: cleanOptions(), expected: editing.id ? editing.modified : undefined };
      let hostId = editing.id;
      if (hostId) await api('PUT', `/hosts/${hostId}`, body);
      else {
        hostId = (await api('POST', '/hosts', body)).id;
        // Saved: a retry after a later step fails changes this host, not a second one.
        editing.id = hostId;
      }
      // And its new edit time, so that retry isn't refused as stale against its own save.
      const fresh = (await api('GET', '/hosts')).hosts ?? [];
      const saved = fresh.find((h) => h.id === hostId);
      editing.modified = saved?.modified;
      // A new router: last in the list, its networks read once back on Account.
      const client = router && editing.protocol === 'ssh' ? saved?.client : null;
      if (client) {
        const list = await loadRouters();
        await saveRouters([...list.filter((r) => r.id !== client), { id: client, networks: [] }]);
        handoff.detect = client;
      }
      onClose(hostId);
    } catch (e) {
      error = e.message;
      if (e.status === 409) onStale();
    }
    busy = false;
  }

  const edited = (secs) => (secs ? new Date(secs * 1000).toLocaleString([], { dateStyle: 'medium', timeStyle: 'short' }) : '');

  // The key (or certificate) trusted for the host being edited, forgotten so
  // the next connection shows it and asks again, as the app's Trusted Servers.
  async function forgetKey() {
    busy = true;
    try {
      await api('DELETE', `/hosts/${editing.id}/key`);
      editing.trusted = false;
      editing.fingerprint = null;
      forgetting = false;
      toast(t('hostEditorKeyForgotten', { name: editing.label }));
    } catch (e) {
      toast(e.message, { error: true });
    }
    busy = false;
  }
  // A certificate's hex fingerprint in pairs, as the app shows it.

  // The protocol tiles, and arrow keys between them as a radio group has.
  // In the app's order, SFTP (SSH opened at its files) beside SSH.
  const PROTOCOLS = [['ssh', 'SSH', 'terminal-window', t('editorProtocolSshBody')], ['sftp', 'SFTP', 'folders', t('editorProtocolSftpBody')], ['rdp', 'RDP', 'desktop-tower', t('editorProtocolRdpBody')], ['vnc', 'VNC', 'monitor-play', t('editorProtocolVncBody')]];
  function pickProtocol(value) {
    editing.protocol = value;
    protocolChanged();
  }
  function protocolKey(e, value) {
    const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
    if (!step) return;
    e.preventDefault();
    const at = PROTOCOLS.findIndex(([v]) => v === value);
    const next = PROTOCOLS[(at + step + PROTOCOLS.length) % PROTOCOLS.length][0];
    pickProtocol(next);
    e.currentTarget.parentElement.querySelectorAll('[role="radio"]')[PROTOCOLS.findIndex(([v]) => v === next)]?.focus();
  }
</script>

<Modal title={editing.id ? t('editorEditTitle') : router ? t('wakeRouterAddTitle') : t('editorAddTitle')} onClose={() => onClose(editing.id && !host.id ? editing.id : null)}
  {held} onHeld={() => (discarding = true)} phoneFull>
  {#snippet headAction()}
    <button class="button primary small" form="host-editor-form" disabled={busy}>{editing.id ? t('editorSave') : t('editorAdd')}</button>
  {/snippet}
  {#snippet children(close)}
    <form class="form" id="host-editor-form" onsubmit={(e) => { e.preventDefault(); save(); }}>
      <!-- As the app's editor, in its order: Protocol, Connection, Display,
           Network, Group and Tags, Notes. Sharing is from its menu, as the app's. -->
      <h3>{t('editorSectionProtocol')}</h3>
      <div class="tiles" role="radiogroup" aria-label={t('editorSectionProtocol')}>
        <!-- A radio group to the keyboard too: one stop, arrows to move. -->
        {#each PROTOCOLS as [value, label, icon, body] (value)}
          <button type="button" class="tile" role="radio" aria-checked={editing.protocol === value}
            tabindex={editing.protocol === value || !PROTOCOLS.some(([v]) => v === editing.protocol) && value === 'ssh' ? 0 : -1}
            onclick={() => pickProtocol(value)} onkeydown={(e) => protocolKey(e, value)}>
            <span class="tile-top"><Icon name={icon} size={20} /><span class="tick"><Icon name="check" size={16} /></span></span><b>{label}</b><span>{body}</span>
          </button>
        {/each}
      </div>
      {#if editing.id && editing.mine && !router && onAddAgent && !tipDismissed && (editing.protocol === 'rdp' || editing.protocol === 'vnc')}
        <div class="agent-tip">
          <div class="tip-head"><Icon name="monitor-arrow-up" size={20} /><b>{t('editorAgentTipTitle')}</b></div>
          <p>{t('editorAgentTipBody')}</p>
          <div class="tip-actions">
            <button type="button" class="button" onclick={dismissTip}>{t('toastDismiss')}</button>
            <button type="button" class="button primary" onclick={onAddAgent}><Icon name="monitor-arrow-up" size={18} />{t('editorAgentTipAdd')}</button>
          </div>
        </div>
      {/if}
      <h3>{t('editorSectionConnection')}</h3>
      <div class="field"><label for="h-label">{t('editorName')}</label><input id="h-label" bind:value={editing.label} maxlength="60" required>{#if !editing.id && !router}<span class="field-hint">{t('hostEditorNameHint')}</span>{/if}</div>
      <div class="field"><label for="h-address">{t('editorAddress')}</label><input id="h-address" bind:value={editing.address} oninput={addressInput} onblur={splitAddress} placeholder={t('hostEditorAddressPlaceholder')} autocapitalize="off" required>
        <span class="field-hint">{t('hostEditorAddressHint')}</span></div>
      <div class="two">
        <div class="field"><label for="h-port">{t('editorPort')}</label><input id="h-port" type="number" min="1" max="65535" bind:value={editing.port}></div>
        <div class="field"><label for="h-user">{overSsh(editing.protocol) ? t('editorUsername') : t('editorVncUsername')}</label><input id="h-user" bind:value={editing.username} autocapitalize="off" maxlength="64"></div>
      </div>
      {#if editing.protocol === 'rdp'}
        <div class="field"><label for="h-auth">{t('editorAuth')}</label>
          <Select id="h-auth" value={editing.auth} onchange={(v) => (editing.auth = v)}
            options={[{ value: 'auto', label: t('commonAutomatic') }, { value: 'tls', label: t('editorAuthTls') }, { value: 'nla', label: t('editorAuthNla') }]} />
          <span class="field-hint">{t('editorAuthHelp')}</span></div>
      {/if}
      {#if editing.id && editing.mine && editing.trusted}
        <!-- The key this host showed and was trusted with, as the app's
             Trusted Servers: forgotten, the next connection asks again. -->
        <div class="trusted">
          <span class="label">{overSsh(editing.protocol) ? t('hostEditorTrustedKey') : t('hostEditorTrustedCertificate')}</span>
          {#if editing.fingerprint}<code>{fingerprint(editing.fingerprint)}</code>{/if}
          {#if forgetting}
            <span class="field-hint">{t('hostEditorForgetAsk')}</span>
            <span class="row-end">
              <button class="button text small" type="button" onclick={() => (forgetting = false)}>{t('commonCancel')}</button>
              <button class="button danger small" type="button" disabled={busy} onclick={forgetKey}>{t('trustedForget')}</button>
            </span>
          {:else}
            <span class="field-hint">{t('hostEditorForgetHint')}</span>
            <span class="row-end"><button class="button small" type="button" onclick={() => (forgetting = true)}><Icon name="eraser" size={16} />{t('trustedForget')}</button></span>
          {/if}
        </div>
      {/if}
      {#if !overSsh(editing.protocol)}
        <h3>{t('editorSectionDisplay')}</h3>
        <DisplayOptions bind:value={editing.options} rdp={editing.protocol === 'rdp'} />
      {/if}
      {#if editing.mine}
        <h3>{t('editorSectionNetwork')}</h3>
        <div class="field"><label for="h-mac">{t('editorMac')}</label>
          <input id="h-mac" value={editing.options.mac ?? ''} oninput={(e) => (editing.options = { ...editing.options, mac: e.currentTarget.value })} placeholder="aa:bb:cc:dd:ee:ff" autocapitalize="off" spellcheck="false" maxlength="17">
          <span class="field-hint">{t('editorMacHelp')}</span></div>
        {#if editing.options.mac || editing.options.wake_via}
          <div class="field"><label for="h-wake-via">{t('editorWakeThrough')}</label>
            <Select id="h-wake-via" value={editing.options.wake_via ?? ''}
              onchange={(v) => { const o = { ...editing.options }; if (v) o.wake_via = v; else delete o.wake_via; editing.options = o; }}
              options={[{ value: '', label: t('deviceWakeThroughAutomatic') },
                ...(hosts ?? []).filter((x) => x.mine && x.protocol === 'ssh' && x.client && x.id !== editing.id).map((x) => ({ value: x.client, label: x.label })),
                ...(editing.options.wake_via && !(hosts ?? []).some((x) => x.client === editing.options.wake_via) ? [{ value: editing.options.wake_via, label: t('deviceWakeThroughGone') }] : [])]} />
            <span class="field-hint">{t('hostEditorWakeThroughHelp')}</span></div>
        {/if}
      {/if}
      <h3>{t('editorSectionTags')}</h3>
      <div class="field"><label for="h-group">{t('editorGroup')}</label>
        <input id="h-group" list="h-groups" bind:value={editing.group} maxlength="60" placeholder={t('editorGroupHint')}>
        <datalist id="h-groups">{#each [...new Set((hosts ?? []).filter((x) => x.mine && x.group).map((x) => x.group))] as g (g)}<option value={g}></option>{/each}</datalist></div>
      {#if editing.mine}
        <div class="field"><label for="h-tags">{t('hostsTags')}</label>
          <!-- Shown as they'll be kept once the field is left. -->
          <input id="h-tags" bind:value={editing.tagText} placeholder={t('hostEditorTagsHint')} autocapitalize="off"
            onblur={() => (editing.tagText = cleanTagsAll((editing.tagText ?? '').split(',')).join(', '))}></div>
        <label class="check"><input type="checkbox" checked={editing.options.favorite === true} onchange={(e) => (editing.options = { ...editing.options, favorite: e.currentTarget.checked })}> {t('hostEditorFavorite')}</label>
        <h3>{t('editorSectionNotes')}</h3>
        <div class="field"><label for="h-notes">{t('editorSectionNotes')}</label>
          <textarea id="h-notes" rows="3" maxlength="1000" value={editing.options.notes ?? ''} oninput={(e) => (editing.options = { ...editing.options, notes: e.currentTarget.value })} placeholder={t('editorNotesHint')}></textarea>
          <span class="field-hint">{t('hostEditorNotesHelp')}</span></div>
      {/if}
      {#if editing.id && editing.modified}<span class="field-hint">{t('hostEditorLastEdited', { when: edited(editing.modified) })}</span>{/if}
      {#if error}<p class="error" role="alert">{error}</p>{/if}
      <div class="end">
        {#if editing.id && editing.mine && !router && onDelete}
          <button class="button text danger-text delete" type="button" disabled={busy} onclick={() => onDelete(host)}><Icon name="trash" size={18} />{t('editorDeleteHost')}</button>
        {/if}
        <button class="button text wide-only" type="button" onclick={close}>{t('commonCancel')}</button>
        {#if !editing.id && !router}<button class="button" type="button" disabled={busy} onclick={() => quickConnect(close)}>{t('quickTitle')}</button>{/if}
        <button class="button primary wide-only" disabled={busy}>{editing.id ? t('editorSave') : t('editorAdd')}</button>
      </div>
    </form>
    {#if discarding}
      <Modal title={t('editorDiscardTitle')} onClose={() => { discarding = false; thenGo = null; }}>
        {#snippet children()}<p class="muted">{t('editorDiscardBody')}</p>{/snippet}
        {#snippet footer(keep)}
          <button class="button text" type="button" onclick={() => { thenGo = null; keep(); }}>{t('editorKeepEditing')}</button>
          <button class="button danger" type="button" onclick={() => { const go = thenGo; thenGo = null; leaving = true; discarding = false; close(true); go?.(); }}>{t('commonDiscard')}</button>
        {/snippet}
      </Modal>
    {/if}
  {/snippet}
</Modal>

<style>
  .agent-tip { display: flex; flex-direction: column; gap: var(--s2); padding: var(--s4); border-radius: var(--r-md); background: var(--accent-muted); }
  .agent-tip p { margin: 0; color: var(--text-2); }
  .tip-head { display: flex; align-items: center; gap: var(--s2); }
  .tip-head :global(svg) { color: var(--accent); flex: none; }
  .tip-actions { display: flex; gap: var(--s2); justify-content: flex-end; flex-wrap: wrap; }
  .trusted { display: flex; flex-direction: column; gap: 6px; padding: var(--s3) 14px; border: 1px solid var(--border); border-radius: var(--r-md); }
  .trusted .label { font-size: var(--fs-meta); font-weight: 600; }
  .trusted code { font-family: var(--mono); font-size: var(--fs-caption); overflow-wrap: anywhere; color: var(--text-2); }
  .row-end { display: flex; justify-content: flex-end; gap: var(--s2); flex-wrap: wrap; }
  .form { display: flex; flex-direction: column; gap: 14px; }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: var(--fs-meta); font-weight: 600; }
  .check { display: flex; gap: var(--s2); align-items: center; font-size: var(--fs-body); font-weight: 400; }
  .two { display: grid; grid-template-columns: 110px minmax(0, 1fr); gap: var(--s3); }
  .two > .field, .two input { min-width: 0; }
  .end { display: flex; justify-content: flex-end; gap: var(--s2); flex-wrap: wrap; }
  .end .delete { margin-right: auto; }
  .field-hint { font-size: var(--fs-meta); font-weight: 400; color: var(--text-3); }
  .small { font-size: var(--fs-meta); }
  h3 { margin: 10px 0 0; font-size: var(--fs-meta); font-weight: 700; color: var(--text-2); }
  h3:first-child { margin-top: 0; }
  /* The protocols as the app's tiles: a choice you see whole. */
  /* Four across, as the app's; two by two on a phone. */
  .tiles { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: var(--s2); }
  .tile { display: flex; flex-direction: column; align-items: flex-start; gap: var(--s1); padding: var(--s3); border: 1px solid var(--border);
    border-radius: var(--r-md); background: var(--surface); color: var(--text); font: inherit; text-align: left; cursor: pointer; min-width: 0;
    transition: background var(--quick) var(--ease), border-color var(--quick) var(--ease), border-width var(--quick) var(--ease); }
  .tile :global(svg) { color: var(--text-2); }
  .tile-top { display: flex; align-items: center; justify-content: space-between; width: 100%; margin-bottom: var(--s1); }
  /* The chosen one's check, as the app's tile. */
  .tick { display: flex; opacity: 0; transition: opacity var(--quick) var(--ease); }
  @media (prefers-reduced-motion: reduce) { .tile, .tick { transition: none; } }
  .tile[aria-checked='true'] .tick { opacity: 1; }
  .tile > span:last-child { font-size: var(--fs-meta); color: var(--text-2); }
  .tile[aria-checked='true'] { border-color: var(--accent); background: var(--accent-muted); }
  .tile[aria-checked='true'] :global(svg) { color: var(--accent); }
  .tile:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  @media (max-width: 560px) { .tiles { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
  /* A phone: Save is at the top right and the X cancels, as the app's
     full-screen editor. */
  @media (max-width: 760px) { .wide-only { display: none; } }
</style>
