<!-- Wake-on-LAN: everything from the point of view of waking it, as the
     app's Wake screen: what can be woken, a Wake button each (Online once
     it answers), what still needs a MAC address, and how to find one. -->
<script>
  import Modal from './Modal.svelte';
  import StatusDot from './StatusDot.svelte';
  import { t } from './i18n.js';

  // ready: [{ key, name, sub, status, wake }]; notSetUp: [{ key, name, sub, setUp }].
  let { ready, notSetUp, onClose } = $props();

  // The app's guide, but its own finding of addresses on this network
  // (the app scans for them; a browser can't).
  const guide = [t('wakeFindWindows'), t('wakeFindLinux'), t('wakeFindMac'), t('wakeFindFirmware')];
  const lead = (line) => {
    const at = line.indexOf(': ');
    return at > 0 && at <= 12 ? [line.slice(0, at + 1), line.slice(at + 1)] : ['', line];
  };
</script>

<Modal title={t('wakeScreenTitle')} {onClose} wide phoneFull>
  {#snippet children()}
    <p class="muted">{t('wakeScreenIntro')}</p>
    {#if ready.length}
      <h3>{t('wakeReady')}</h3>
      <ul class="rows">
        {#each ready as r (r.key)}
          <li>
            <span class="what"><b>{r.name}</b>
              <span class="sub"><StatusDot status={r.status} size={7} announce={false} /><span class="mono">{r.sub}</span></span></span>
            {#if r.status === 'online'}
              <span class="online">{t('statusOnline')}</span>
            {:else}
              <button class="button small" type="button" onclick={r.wake}>{t('commonWake')}</button>
            {/if}
          </li>
        {/each}
      </ul>
    {/if}
    {#if notSetUp.length}
      <h3>{t('wakeNotSetUp')}</h3>
      <ul class="rows">
        {#each notSetUp as r (r.key)}
          <li>
            <span class="what"><b>{r.name}</b><span class="sub mono">{r.sub}</span></span>
            <button class="button small text" type="button" onclick={r.setUp}>{t('wakeAddMac')}</button>
          </li>
        {/each}
      </ul>
    {/if}
    <h3>{t('wakeFindTitle')}</h3>
    <ul class="guide">
      {#each guide as line, i (i)}
        {@const [head, rest] = lead(line)}
        <li>{#if head}<b>{head}</b>{/if}{rest}</li>
      {/each}
    </ul>
  {/snippet}
  {#snippet footer(close)}
    <button class="button" type="button" onclick={close}>{t('commonClose')}</button>
  {/snippet}
</Modal>

<style>
  h3 { margin: var(--s4) 0 var(--s2); font-size: var(--fs-meta); text-transform: uppercase; letter-spacing: 0.04em; color: var(--text-3); }
  .rows { list-style: none; margin: 0; padding: 0; display: flex; flex-direction: column; }
  .rows li { display: flex; align-items: center; justify-content: space-between; gap: var(--s3); padding: var(--s2) 0; border-bottom: 1px solid var(--border); }
  .rows li:last-child { border-bottom: 0; }
  .what { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
  .what b { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .sub { display: inline-flex; align-items: center; gap: var(--s2); font-size: var(--fs-meta); color: var(--text-3); }
  .mono { font-family: var(--mono); overflow-wrap: anywhere; }
  .online { color: var(--online); font-weight: 600; }
  .guide { margin: 0; padding-left: var(--s4); display: flex; flex-direction: column; gap: var(--s2); color: var(--text-2); }
</style>
