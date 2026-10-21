<!-- Remote Desktop: how a session looks and works in this browser, as the
     app's Remote Desktop settings are for that device. The same choices a
     session's menus make, kept in this browser (the viewer and the web
     console share them), changed here before a session too. -->
<script>
  import Select from './Select.svelte';
  import { t } from './i18n.js';
  import { terminalPrefs, setSpecialKeys } from './terminal-prefs.svelte.js';

  // A choice kept in this browser: read once, written as it changes.
  function kept(key, fallback) {
    try { return localStorage.getItem(key) ?? fallback; } catch { return fallback; }
  }
  function keep(key, value) {
    try { localStorage.setItem(key, value); } catch {}
  }

  let codec = $state(kept('periscope-codec', 'auto'));
  let stats = $state(kept('periscope-viewer-stats', '0') === '1');
  let sendTo = $state(kept('periscope-send-to', 'downloads'));
  let saveTo = $state(kept('periscope-save-to', 'downloads'));
  let touch = $state(kept('periscope-viewer-touch', 'trackpad'));

  // In the app's order (Automatic first, as a session's Video menu).
  const codecs = [
    { value: 'auto', label: t('settingsVideoCodecAuto') },
    { value: 'h264', label: t('settingsVideoCodecH264') },
    { value: 'h265', label: t('settingsVideoCodecH265') },
  ];
  const touches = [
    { value: 'trackpad', label: t('settingsTouchTrackpad') },
    { value: 'direct', label: t('settingsTouchDirect') },
  ];
  // A touch screen's choice only matters where there is one.
  const touchScreen = typeof matchMedia === 'function' && matchMedia('(pointer: coarse)').matches;
</script>

<section class="card panel" aria-labelledby="remote-desktop">
  <h2 id="remote-desktop">{t('settingsRemoteDesktop')}</h2>

  <div class="setting column">
    <span class="what"><span class="label" id="codec-label">{t('settingsVideoCodec')}</span>
      <span class="hint">{t('settingsVideoCodecBody')}</span></span>
    <Select variant="inline" label={t('settingsVideoCodec')} value={codec} options={codecs}
      onchange={(v) => { codec = v; keep('periscope-codec', v); }} />
  </div>

  <label class="setting">
    <span class="what"><span class="label">{t('statsShow')}</span>
      <span class="hint">{t('settingsStatsBody')}</span></span>
    <input type="checkbox" role="switch" class="switch" checked={stats}
      onchange={(e) => { stats = e.currentTarget.checked; keep('periscope-viewer-stats', stats ? '1' : '0'); }}>
  </label>

  <label class="setting">
    <span class="what"><span class="label">{t('settingsChooseSendFolder')}</span>
      <span class="hint">{t('settingsChooseSendFolderBody')}</span></span>
    <input type="checkbox" role="switch" class="switch" checked={sendTo === 'ask'}
      onchange={(e) => { sendTo = e.currentTarget.checked ? 'ask' : 'downloads'; keep('periscope-send-to', sendTo); }}>
  </label>

  <label class="setting">
    <span class="what"><span class="label">{t('settingsChooseSaveFolder')}</span>
      <span class="hint">{t('settingsChooseSaveFolderBody')}</span></span>
    <input type="checkbox" role="switch" class="switch" checked={saveTo === 'ask'}
      onchange={(e) => { saveTo = e.currentTarget.checked ? 'ask' : 'downloads'; keep('periscope-save-to', saveTo); }}>
  </label>

  {#if touchScreen}
    <!-- As the app's Show Key Bar: the key row in a terminal and a remote
         desktop's Special Keys, open from the start. Only a touch screen
         has them open by itself. -->
    <label class="setting">
      <span class="what"><span class="label">{t('settingsShowKeyBar')}</span>
        <span class="hint">{t('settingsShowKeyBarBody')}</span></span>
      <input type="checkbox" role="switch" class="switch" checked={terminalPrefs.specialKeys}
        onchange={(e) => setSpecialKeys(e.currentTarget.checked)}>
    </label>
    <div class="setting column">
      <span class="what"><span class="label">{t('settingsTouchMode')}</span>
        <span class="hint">{touch === 'direct' ? t('settingsTouchDirectBody') : t('settingsTouchTrackpadBody')}</span></span>
      <Select variant="inline" label={t('settingsTouchMode')} value={touch} options={touches}
        onchange={(v) => { touch = v; keep('periscope-viewer-touch', v); }} />
    </div>
  {/if}
</section>

<style>
  .setting { display: flex; align-items: center; justify-content: space-between; gap: var(--s4); flex-wrap: wrap; }
  /* A choice with a long name goes under what it's about, not beside it. */
  .setting.column { flex-direction: column; align-items: flex-start; gap: var(--s2); }
  .setting.column .what { flex: none; width: 100%; }
  .what { display: flex; flex-direction: column; gap: 2px; flex: 1 1 0; min-width: 0; }
  .label { font-weight: 600; }
  .hint { font-size: var(--fs-meta); color: var(--text-3); }
  .switch { appearance: none; position: relative; width: 44px; height: 26px; flex: none; margin: 0; border-radius: var(--r-md);
    background: var(--border-strong); cursor: pointer; transition: background var(--quick); }
  .switch::before { content: ''; position: absolute; top: 3px; left: 3px; width: 20px; height: 20px; border-radius: 50%;
    background: #fff; transition: transform var(--quick); }
  .switch:checked { background: var(--accent-fill); }
  .switch:checked::before { transform: translateX(18px); background: var(--on-accent); }
  .switch:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
</style>
