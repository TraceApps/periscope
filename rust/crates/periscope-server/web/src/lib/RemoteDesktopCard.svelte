<!-- Remote Desktop: how a session looks and works in this browser, as the
     app's Remote Desktop settings are for that device. The same choices a
     session's menus make, kept in this browser (the viewer and the web
     console share them), changed here before a session too. -->
<script>
  import Select from './Select.svelte';
  import RowTile from './RowTile.svelte';
  import { t } from './i18n.js';
  import { terminalPrefs, setSpecialKeys } from './terminal-prefs.svelte.js';
  import * as sessionPrefs from './session-prefs.js';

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
  let confirmAsk = $state(sessionPrefs.confirmDisconnect());
  let speed = $state(sessionPrefs.pointerSpeed());
  let magnifier = $state(sessionPrefs.magnifier());
  let natural = $state(sessionPrefs.naturalScroll());
  let clipboard = $state(sessionPrefs.shareClipboard());
  let followCursor = $state(sessionPrefs.followCursor());
  let followFocus = $state(sessionPrefs.followFocus());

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

  <div class="setting column tiled top">
    <RowTile icon="film-strip" />
    <span class="what"><span class="label" id="codec-label">{t('settingsVideoCodec')}</span>
      <span class="hint">{t('settingsVideoCodecBody')}</span></span>
    <Select variant="inline" label={t('settingsVideoCodec')} value={codec} options={codecs}
      onchange={(v) => { codec = v; keep('periscope-codec', v); }} />
  </div>

  <label class="setting tiled">
    <RowTile icon="chart-line-up" />
    <span class="what"><span class="label">{t('statsShow')}</span>
      <span class="hint">{t('settingsStatsBody')}</span></span>
    <input type="checkbox" role="switch" class="switch" checked={stats}
      onchange={(e) => { stats = e.currentTarget.checked; keep('periscope-viewer-stats', stats ? '1' : '0'); }}>
  </label>

  <!-- As the app's, under Show Stats: a computer with several monitors,
       one shown, goes to the monitor its pointer or its window in use goes
       to. The viewer's Monitors menu turns them on and off too. -->
  <label class="setting tiled">
    <RowTile icon="footprints" />
    <span class="what"><span class="label">{t('sessionFollowCursor')}</span>
      <span class="hint">{t('settingsFollowCursorBody')}</span></span>
    <input type="checkbox" role="switch" class="switch" checked={followCursor}
      onchange={(e) => { followCursor = e.currentTarget.checked; sessionPrefs.keep(sessionPrefs.KEYS.followCursor, followCursor ? '1' : '0'); }}>
  </label>

  <label class="setting tiled">
    <RowTile icon="browsers" />
    <span class="what"><span class="label">{t('sessionFollowFocus')}</span>
      <span class="hint">{t('settingsFollowFocusBody')}</span></span>
    <input type="checkbox" role="switch" class="switch" checked={followFocus}
      onchange={(e) => { followFocus = e.currentTarget.checked; sessionPrefs.keep(sessionPrefs.KEYS.followFocus, followFocus ? '1' : '0'); }}>
  </label>

  <label class="setting tiled">
    <RowTile icon="target" />
    <span class="what"><span class="label">{t('settingsChooseSendFolder')}</span>
      <span class="hint">{t('settingsChooseSendFolderBody')}</span></span>
    <input type="checkbox" role="switch" class="switch" checked={sendTo === 'ask'}
      onchange={(e) => { sendTo = e.currentTarget.checked ? 'ask' : 'downloads'; keep('periscope-send-to', sendTo); }}>
  </label>

  <label class="setting tiled">
    <RowTile icon="floppy-disk" />
    <span class="what"><span class="label">{t('settingsChooseSaveFolder')}</span>
      <span class="hint">{t('settingsChooseSaveFolderBody')}</span></span>
    <input type="checkbox" role="switch" class="switch" checked={saveTo === 'ask'}
      onchange={(e) => { saveTo = e.currentTarget.checked ? 'ask' : 'downloads'; keep('periscope-save-to', saveTo); }}>
  </label>

  <!-- As the app's: asks before Disconnect ends a live session, or this tab
       closes on one. -->
  <label class="setting tiled">
    <RowTile icon="hand" />
    <span class="what"><span class="label">{t('settingsConfirmDisconnect')}</span>
      <span class="hint">{t('settingsConfirmDisconnectBody')}</span></span>
    <input type="checkbox" role="switch" class="switch" checked={confirmAsk}
      onchange={(e) => { confirmAsk = e.currentTarget.checked; sessionPrefs.keep(sessionPrefs.KEYS.confirmDisconnect, confirmAsk ? '1' : '0'); }}>
  </label>

  <!-- As the app's Share Clipboard: this browser's choice, for the desktop
       page and the agent's viewer. Off, a session neither reads nor writes
       this device's clipboard by itself; More's own items still do. -->
  <label class="setting tiled">
    <RowTile icon="clipboard" />
    <span class="what"><span class="label">{t('settingsShareClipboard')}</span>
      <span class="hint">{t('settingsShareClipboardBody')}</span></span>
    <input type="checkbox" role="switch" class="switch" checked={clipboard}
      onchange={(e) => { clipboard = e.currentTarget.checked; sessionPrefs.keep(sessionPrefs.KEYS.shareClipboard, clipboard ? '1' : '0'); }}>
  </label>

  {#if touchScreen}
    <!-- The app's touch choices, in its order (tests/touch-order.test.mjs). -->
    <div class="setting column tiled top">
      <RowTile icon="hand-tap" />
      <span class="what"><span class="label">{t('settingsTouchMode')}</span>
        <span class="hint">{touch === 'direct' ? t('settingsTouchDirectBody') : t('settingsTouchTrackpadBody')}</span></span>
      <Select variant="inline" label={t('settingsTouchMode')} value={touch} options={touches}
        onchange={(v) => { touch = v; keep('periscope-viewer-touch', v); }} />
    </div>
    <!-- Its words over the slider, as the app's (beside it, a phone's
         width left the words a word to a line). -->
    <div class="setting column tiled top">
      <RowTile icon="cursor" />
      <span class="what"><label class="label" for="pointer-speed">{t('settingsPointerSpeed')}</label>
        <span class="hint">{t('settingsPointerSpeedBody')}</span></span>
      <div class="slider">
        <input id="pointer-speed" type="range" min="0.5" max="2" step="0.1" value={speed}
          oninput={(e) => { speed = sessionPrefs.pointerSpeed(e.currentTarget.value); sessionPrefs.keep(sessionPrefs.KEYS.pointerSpeed, speed); }}>
        <span class="value">{speed.toFixed(1)}×</span>
      </div>
    </div>
    {#if touch === 'direct'}
      <label class="setting tiled">
        <RowTile icon="magnifying-glass-plus" />
        <span class="what"><span class="label">{t('settingsMagnifier')}</span>
          <span class="hint">{t('settingsMagnifierBody')}</span></span>
        <input type="checkbox" role="switch" class="switch" checked={magnifier}
          onchange={(e) => { magnifier = e.currentTarget.checked; sessionPrefs.keep(sessionPrefs.KEYS.magnifier, magnifier ? '1' : '0'); }}>
      </label>
    {/if}
    <label class="setting tiled">
      <RowTile icon="arrows-vertical" />
      <span class="what"><span class="label">{t('settingsNaturalScroll')}</span>
        <span class="hint">{t('settingsNaturalScrollBody')}</span></span>
      <input type="checkbox" role="switch" class="switch" checked={natural}
        onchange={(e) => { natural = e.currentTarget.checked; sessionPrefs.keep(sessionPrefs.KEYS.naturalScroll, natural ? '1' : '0'); }}>
    </label>
    <!-- As the app's Show Key Bar: the key row in a terminal and a remote
         desktop's Special Keys, open from the start. Only a touch screen
         has them open by itself. -->
    <label class="setting tiled">
      <RowTile icon="option" />
      <span class="what"><span class="label">{t('settingsShowKeyBar')}</span>
        <span class="hint">{t('settingsShowKeyBarBody')}</span></span>
      <input type="checkbox" role="switch" class="switch" checked={terminalPrefs.specialKeys}
        onchange={(e) => setSpecialKeys(e.currentTarget.checked)}>
    </label>
  {/if}
</section>

<style>
  .setting { display: flex; align-items: center; justify-content: space-between; gap: var(--s4); flex-wrap: wrap; }
  /* A choice with a long name goes under what it's about, not beside it. */
  .setting.column { flex-direction: column; align-items: flex-start; gap: var(--s2); }
  .setting.column .what { flex: none; width: 100%; }
  .what { display: flex; flex-direction: column; gap: 2px; flex: 1 1 0; min-width: 0; }
  .label { font-weight: 600; }
  .slider { display: flex; align-items: center; gap: var(--s3); }
  .slider input { width: 180px; accent-color: var(--accent); }
  .value { min-width: 44px; text-align: right; font-variant-numeric: tabular-nums; color: var(--text-2); }
  .hint { font-size: var(--fs-meta); color: var(--text-3); }
  .switch { appearance: none; position: relative; width: 44px; height: 26px; flex: none; margin: 0; border-radius: var(--r-md);
    background: var(--border-strong); cursor: pointer; transition: background var(--quick); }
  .switch::before { content: ''; position: absolute; top: 3px; left: 3px; width: 20px; height: 20px; border-radius: 50%;
    background: #fff; transition: transform var(--quick); }
  .switch:checked { background: var(--accent-fill); }
  .switch:checked::before { transform: translateX(18px); background: var(--on-accent); }
  .switch:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
</style>
