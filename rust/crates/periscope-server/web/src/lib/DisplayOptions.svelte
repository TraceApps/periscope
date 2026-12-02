<!-- The picture and connection choices for a remote desktop, as the app's host
     settings have them: quality, text size, desktop size, keyboard layout and
     the desktop effects. Anything left on its first choice is left out, so
     the host's (or the server's) own choice applies. -->
<script>
  import Select from './Select.svelte';
  import { t } from './i18n.js';
  // [serverSize]: offer the server's own size (VNC), which is a choice for one
  // session: the host keeps a size, or the window's.
  let { value = $bindable({}), rdp = true, serverSize = false } = $props();

  const set = (key, v, empty) => {
    const next = { ...value };
    if (v === empty) delete next[key]; else next[key] = v;
    value = next;
  };
  const effects = [['wallpaper', t('editorWallpaper')], ['animations', t('editorAnimations')], ['visual_styles', t('editorVisualStyles')], ['font_smoothing', t('editorFontSmoothing')]];
  const layouts = [[0, t('hostEditorComputersOwn')], [0x0409, t('layoutUs')], [0x0809, t('layoutUk')], [0x0407, t('layoutGerman')], [0x0807, t('layoutSwissGerman')], [0x040c, t('layoutFrench')],
    [0x040a, t('layoutSpanish')], [0x0410, t('layoutItalian')], [0x0816, t('layoutPortuguese')], [0x041d, t('layoutSwedish')], [0x0414, t('layoutNorwegian')], [0x0406, t('layoutDanish')]];
  // The app's sizes, and one kept on the host that isn't among them.
  const PRESETS = ['1280x720', '1600x900', '1920x1080', '2560x1440', '3840x2160'];
  const sizes = $derived([
    ['', t('editorResolutionMatch')],
    ...(serverSize && !rdp ? [['server', t('editorResolutionServer')]] : []),
    ...[...PRESETS, ...(value.size && value.size !== 'server' && !PRESETS.includes(value.size) ? [value.size] : [])].map((v) => [v, v.replace('x', ' × ')]),
  ]);
  const sizeHint = $derived(!value.size
    ? (rdp ? t('editorResolutionMatchBody') : t('editorResolutionMatchVncBody'))
    : value.size === 'server' ? t('editorResolutionServerBody')
    : rdp ? t('editorResolutionFixedBody')
    : t('editorResolutionFixedVncBody'));
  const tri = (k) => (value[k] === true ? 'on' : value[k] === false ? 'off' : '');
  const setTri = (k, v) => set(k, v === 'on' ? true : v === 'off' ? false : null, null);
</script>

<details class="opts">
  <summary>{t('hostEditorDisplayOptions')}</summary>
  <div class="grid">
    <label class="f"><span>{t('settingsQuality')}</span>
      <Select label={t('settingsQuality')} value={value.quality ?? 'balanced'} onchange={(v) => set('quality', v, 'balanced')}
        options={[{ value: 'auto', label: t('commonAutomatic') }, { value: 'best', label: t('settingsQualityBest') }, { value: 'balanced', label: t('settingsQualityBalanced') }, { value: 'bandwidth', label: t('settingsQualityBandwidth') }]} /></label>
    <label class="f"><span>{t('editorResolution')}</span>
      <Select label={t('editorResolution')} value={value.size ?? ''} onchange={(v) => set('size', v, '')} options={sizes.map(([v, label]) => ({ value: v, label }))} /><span class="sub">{sizeHint}</span></label>
    <label class="f"><span>{t('hostEditorTextSize')}</span>
      <Select label={t('hostEditorTextSize')} value={value.scale ?? 0} onchange={(v) => set('scale', v, 0)}
        options={[{ value: 0, label: t('hostEditorComputersOwn') }, ...[100, 125, 150, 175, 200, 250, 300].map((n) => ({ value: n, label: `${n}%` }))]} /></label>
    <label class="f"><span>{t('settingsRemoteLayout')}</span>
      <Select label={t('settingsRemoteLayout')} value={value.layout ?? 0} onchange={(v) => set('layout', v, 0)} options={layouts.map(([v, label]) => ({ value: v, label }))} /></label>
    {#if rdp}
      {#each effects as [k, label] (k)}
        <label class="f"><span>{label}</span>
          <Select {label} value={tri(k)} onchange={(v) => setTri(k, v)}
            options={[{ value: '', label: t('editorEffectByQuality') }, { value: 'on', label: t('editorOn') }, { value: 'off', label: t('editorOff') }]} /></label>
      {/each}
    {/if}
  </div>
  <span class="hint">{rdp ? t('hostEditorEffectsHint') : t('hostEditorVncSizeHint')}</span>
</details>

<details class="opts">
  <summary>{t('hostEditorConnectionOptions')}</summary>
  <div class="grid">
    {#if rdp}
      <label class="f"><span>{t('editorGateway')}</span>
        <input value={value.gateway ?? ''} placeholder="gateway.example.com:443" autocapitalize="off" maxlength="255"
          oninput={(e) => set('gateway', e.currentTarget.value.trim(), '')}></label>
      <label class="f"><span>{t('editorGatewayUsername')}</span>
        <input value={value.gateway_user ?? ''} autocapitalize="off" maxlength="255"
          oninput={(e) => set('gateway_user', e.currentTarget.value.trim(), '')}></label>
    {/if}
    {#if rdp}
      <label class="check"><input type="checkbox" checked={value.sound !== false} onchange={(e) => set('sound', e.currentTarget.checked, true)}> {t('settingsPlayAudio')}</label>
      <label class="check"><input type="checkbox" checked={value.drive !== false} onchange={(e) => set('drive', e.currentTarget.checked, true)}> {t('sessionSharedFiles')}</label>
      <label class="check"><input type="checkbox" checked={value.microphone === true} onchange={(e) => set('microphone', e.currentTarget.checked, false)}> {t('editorMicrophone')} <span class="sub">{t('hostEditorMicrophoneNote')}</span></label>
    {/if}
    <label class="check"><input type="checkbox" checked={value.view_only === true} onchange={(e) => set('view_only', e.currentTarget.checked, false)}> {t('editorViewOnly')} <span class="sub">{t('hostEditorViewOnlyNote')}</span></label>
  </div>
  <span class="hint">{t('hostEditorPasswordsNote')}</span>
</details>

<style>
  .opts { border: 1px solid var(--border); border-radius: var(--r-md); padding: 10px 14px; }
  summary { cursor: pointer; font-size: var(--fs-meta); font-weight: 600; }
  .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(190px, 1fr)); gap: var(--s3) 14px; margin-top: var(--s3); }
  .f { display: flex; flex-direction: column; gap: 6px; font-size: var(--fs-meta); font-weight: 600; }
  .f input:focus { outline: 2px solid transparent; border-color: var(--accent); box-shadow: inset 0 0 0 0.5px var(--accent); }
  .f input { height: 40px; padding: 0 10px; border-radius: var(--r-md); border: 1px solid var(--border); background: var(--field); color: var(--text); font-size: var(--fs-body); font-weight: 400; }
  .check { display: flex; gap: var(--s2); align-items: center; font-size: var(--fs-body); font-weight: 400; }
  @media (pointer: coarse) { .check { min-height: var(--min-tap); } }
  .check .sub, .f .sub { color: var(--text-3); font-size: var(--fs-meta); font-weight: 400; }
  .opts + .opts { margin-top: 10px; }
  .hint { display: block; margin-top: 10px; font-size: var(--fs-meta); font-weight: 400; color: var(--text-3); }
</style>
