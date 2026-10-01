<!-- Account > Appearance: how this page looks in this browser, as the
     app's Appearance settings. Each change shows at once. -->
<script>
  import { ACCENTS, appearance, resolvedTheme, save } from './appearance.svelte.js';

  const themes = [['system', 'System'], ['light', 'Light'], ['dark', 'Dark']];
  // Periscope's own accent is the first; none chosen is it too.
  const accent = $derived(appearance.accent ?? ACCENTS[0][0]);
  const custom = $derived(!ACCENTS.some(([hex]) => hex === accent));
  const dark = $derived(appearance.theme === 'system' ? resolvedTheme() === 'dark' : appearance.theme === 'dark');

  function set(key, value) {
    appearance[key] = value;
    save();
  }
</script>

<section class="card">
  <h2>Appearance</h2>
  <p class="muted">How this page looks, in this browser.</p>

  <div class="setting">
    <span class="label" id="theme-label">Theme</span>
    <div class="choice" role="radiogroup" aria-labelledby="theme-label">
      {#each themes as [value, label] (value)}
        <button type="button" role="radio" aria-checked={appearance.theme === value} class:on={appearance.theme === value}
          onclick={() => set('theme', value)}>{label}</button>
      {/each}
    </div>
  </div>

  <div class="setting column">
    <span class="label" id="accent-label">Accent</span>
    <div class="swatches" role="radiogroup" aria-labelledby="accent-label">
      {#each ACCENTS as [hex, name], i (hex)}
        <button type="button" role="radio" class="swatch" class:on={accent === hex} aria-checked={accent === hex}
          title={name} aria-label={name} style="--swatch: {hex}"
          onclick={() => set('accent', i === 0 ? null : hex)}></button>
      {/each}
      <!-- Any color, from the browser's picker. -->
      <label class="swatch rainbow" class:on={custom} title="Custom Color">
        <span class="visually-hidden">Custom Color</span>
        <input type="color" value={accent} onchange={(e) => set('accent', e.currentTarget.value)}>
      </label>
    </div>
    <span class="hint">Buttons, links and what's selected take it, as in the app.</span>
  </div>

  <label class="setting">
    <span class="what"><span class="label">Pure Black</span>
      <span class="hint">{dark ? 'True black in the dark, for OLED screens.' : 'For the dark theme.'}</span></span>
    <input type="checkbox" class="switch" checked={appearance.black} disabled={!dark}
      onchange={(e) => set('black', e.currentTarget.checked)}>
  </label>

  <div class="setting">
    <label class="label" for="text-size">Text Size</label>
    <div class="slider">
      <input id="text-size" type="range" min="0.85" max="1.3" step="0.05" value={appearance.scale}
        onchange={(e) => set('scale', Number(e.currentTarget.value))}>
      <span class="value">{Math.round(appearance.scale * 100)}%</span>
    </div>
  </div>

  <label class="setting">
    <span class="what"><span class="label">Compact</span>
      <span class="hint">Tighter spacing, more on screen.</span></span>
    <input type="checkbox" class="switch" checked={appearance.compact} onchange={(e) => set('compact', e.currentTarget.checked)}>
  </label>

  <label class="setting">
    <span class="what"><span class="label">Reduce Motion</span>
      <span class="hint">No sliding or fading, on top of the system's setting.</span></span>
    <input type="checkbox" class="switch" checked={appearance.calm} onchange={(e) => set('calm', e.currentTarget.checked)}>
  </label>
</section>

<style>
  .card { display: flex; flex-direction: column; gap: 16px; padding: 24px; border: 1px solid var(--border); border-radius: 14px;
    background: var(--surface); }
  .setting { display: flex; align-items: center; justify-content: space-between; gap: 16px; flex-wrap: wrap; }
  .setting.column { flex-direction: column; align-items: flex-start; gap: 10px; }
  .what { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
  .label { font-weight: 600; }
  .hint { font-size: 13px; color: var(--text-3); }
  .choice { display: flex; gap: 4px; padding: 3px; border-radius: 10px; background: var(--raised); border: 1px solid var(--border); }
  .choice button { border: 0; background: transparent; color: var(--text-2); font-size: 14px; padding: 6px 14px; border-radius: 7px;
    cursor: pointer; }
  .choice button.on { background: var(--accent-muted); color: var(--accent); font-weight: 600; }
  .swatches { display: flex; flex-wrap: wrap; gap: 6px; }
  .swatch { position: relative; width: 34px; height: 34px; padding: 0; border-radius: 50%; cursor: pointer;
    border: 2px solid transparent; background: var(--swatch) content-box; padding: 3px; }
  .swatch.on { border-color: var(--text); }
  .rainbow { background: conic-gradient(#ff5e5e, #ffd447, #5ee07a, #45d6c6, #5a8cff, #d55eff, #ff5e5e) content-box; overflow: hidden; }
  .rainbow input { position: absolute; inset: 0; width: 100%; height: 100%; opacity: 0; cursor: pointer; }
  .slider { display: flex; align-items: center; gap: 12px; }
  .slider input { width: 180px; accent-color: var(--accent); }
  .value { min-width: 44px; text-align: right; font-variant-numeric: tabular-nums; color: var(--text-2); }
  .switch { appearance: none; position: relative; width: 44px; height: 26px; flex: none; margin: 0; border-radius: 13px;
    background: var(--border-strong); cursor: pointer; transition: background 0.15s; }
  .switch::before { content: ''; position: absolute; top: 3px; left: 3px; width: 20px; height: 20px; border-radius: 50%;
    background: #fff; transition: transform 0.15s; }
  .switch:checked { background: var(--accent); }
  .switch:checked::before { transform: translateX(18px); }
  .switch:disabled { opacity: 0.4; cursor: default; }
  .switch:focus-visible, .swatch:focus-visible, .choice button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .rainbow:focus-within { outline: 2px solid var(--accent); outline-offset: 2px; }
</style>
