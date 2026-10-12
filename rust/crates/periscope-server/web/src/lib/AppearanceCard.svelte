<!-- Settings > Appearance: how this page looks in this browser, as the
     app's Appearance settings. Each change shows at once. -->
<script>
  import CustomColorDialog from './CustomColorDialog.svelte';
  import Icon from './Icon.svelte';
  import Segmented from './Segmented.svelte';
  import { ACCENTS, appearance, chose, resolvedTheme, save } from './appearance.svelte.js';

  const themes = [{ value: 'system', label: 'System' }, { value: 'light', label: 'Light' }, { value: 'dark', label: 'Dark' }];
  // Periscope's own accent is the first; none chosen is it too.
  const accent = $derived(appearance.accent ?? ACCENTS[0][0]);
  const custom = $derived(!ACCENTS.some(([hex]) => hex === accent));
  const dark = $derived(appearance.theme === 'system' ? resolvedTheme() === 'dark' : appearance.theme === 'dark');

  let picking = $state(false);

  // Dark or white, whichever reads on [hex] (the check on a swatch).
  function onSwatch(hex) {
    const n = parseInt(hex.slice(1), 16);
    const [r, g, b] = [(n >> 16) & 255, (n >> 8) & 255, n & 255].map((v) => {
      const c = v / 255;
      return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
    });
    return 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.4 ? 'rgb(0 0 0 / 0.87)' : '#fff';
  }

  function set(key, value) {
    appearance[key] = value;
    save();
    chose(key);
  }
</script>

<section class="card">
  <h2>Appearance</h2>
  <p class="muted">Theme, accent and motion follow your account (the app's too); text size and spacing are for this browser.</p>

  <div class="setting">
    <span class="label">Theme</span>
    <Segmented label="Theme" options={themes} value={appearance.theme} onchange={(v) => set('theme', v)} />
  </div>

  <div class="setting column">
    <span class="label" id="accent-label">Accent</span>
    <div class="swatches" role="radiogroup" aria-labelledby="accent-label">
      {#each ACCENTS as [hex, name], i (hex)}
        <button type="button" role="radio" class="swatch" class:on={accent === hex} aria-checked={accent === hex}
          title={name} aria-label={name} style:--swatch={hex} style:--mark={onSwatch(hex)}
          onclick={() => set('accent', i === 0 ? null : hex)}>{#if accent === hex}<Icon name="check" size={18} />{/if}</button>
      {/each}
      {#if custom}
        <button type="button" role="radio" class="swatch on" aria-checked="true" title="Custom Color ({accent.toUpperCase()})"
          aria-label="Custom Color" style:--swatch={accent} style:--mark={onSwatch(accent)}
          onclick={() => (picking = true)}><Icon name="check" size={18} /></button>
      {/if}
      <!-- Any color, by hue, saturation and brightness. -->
      <button type="button" class="swatch rainbow" title="Custom Color" aria-label="Custom Color" aria-haspopup="dialog"
        onclick={() => (picking = true)}><Icon name="eyedropper" size={18} /></button>
    </div>
    <span class="hint">Buttons, links and what's selected take it, as in the app.</span>
  </div>

  <label class="setting">
    <span class="what"><span class="label">Pure Black</span>
      <span class="hint">{dark ? 'True black in the dark, for OLED screens.' : 'For the dark theme.'}</span></span>
    <input type="checkbox" role="switch" class="switch" checked={appearance.black} disabled={!dark}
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
    <span class="what"><span class="label">Tight Spacing</span>
      <span class="hint">Tighter spacing, more on screen.</span></span>
    <input type="checkbox" role="switch" class="switch" checked={appearance.compact} onchange={(e) => set('compact', e.currentTarget.checked)}>
  </label>

  <label class="setting">
    <span class="what"><span class="label">Reduce Motion</span>
      <span class="hint">No sliding or fading, on top of the system's setting.</span></span>
    <input type="checkbox" role="switch" class="switch" checked={appearance.calm} onchange={(e) => set('calm', e.currentTarget.checked)}>
  </label>
</section>

{#if picking}
  <CustomColorDialog initial={accent} onPick={(hex) => { picking = false; if (hex) set('accent', hex === ACCENTS[0][0] ? null : hex); }} />
{/if}

<style>
  .card { display: flex; flex-direction: column; gap: 16px; padding: 24px; border: 1px solid var(--border); border-radius: var(--r-md);
    background: var(--surface); }
  .setting { display: flex; align-items: center; justify-content: space-between; gap: 16px; flex-wrap: wrap; }
  .setting.column { flex-direction: column; align-items: flex-start; gap: 10px; }
  .what { display: flex; flex-direction: column; gap: 2px; flex: 1 1 0; min-width: 0; }
  .label { font-weight: 600; }
  .hint { font-size: 13px; color: var(--text-3); }
  .swatches { display: flex; flex-wrap: wrap; gap: 12px; }
  .swatch { display: inline-flex; align-items: center; justify-content: center; width: 38px; height: 38px; padding: 3px;
    border-radius: 50%; border: 2px solid transparent; background: var(--swatch) content-box; color: var(--mark);
    cursor: pointer; transition: border-color 0.15s; }
  .swatch.on { border-color: var(--text); }
  .swatch :global(svg) { stroke-width: 2.4; }
  .rainbow { color: #fff; background: conic-gradient(from 90deg, #ff5e5e, #ffd447, #5ee07a, #45d6c6, #5a8cff, #d55eff, #ff5e5e) content-box; }
  .slider { display: flex; align-items: center; gap: 12px; }
  .slider input { width: 180px; accent-color: var(--accent); }
  .value { min-width: 44px; text-align: right; font-variant-numeric: tabular-nums; color: var(--text-2); }
  .switch { appearance: none; position: relative; width: 44px; height: 26px; flex: none; margin: 0; border-radius: var(--r-md);
    background: var(--border-strong); cursor: pointer; transition: background 0.15s; }
  .switch::before { content: ''; position: absolute; top: 3px; left: 3px; width: 20px; height: 20px; border-radius: 50%;
    background: #fff; transition: transform 0.15s; }
  .switch:checked { background: var(--accent-fill); }
  .switch:checked::before { transform: translateX(18px); background: var(--on-accent); }
  .switch:disabled { opacity: 0.4; cursor: default; }
  .switch:focus-visible, .swatch:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
</style>
