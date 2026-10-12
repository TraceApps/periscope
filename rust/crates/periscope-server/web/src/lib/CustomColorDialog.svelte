<!-- Picks any color by hue, saturation and brightness, or typed as a hex
     code or red, green and blue, each kept in step with the others, as the
     app's Custom Accent dialog does (and the Trace apps'). onPick gets the
     color (#rrggbb), or nothing when it's canceled. -->
<script>
  import { t } from './i18n.js';
  import Modal from './Modal.svelte';
  import { fromHsv, toHsv } from './appearance.svelte.js';

  let { initial, onPick } = $props();

  // Where it starts; the dialog is made afresh each time it opens.
  // svelte-ignore state_referenced_locally
  let hsv = $state(toHsv(initial));
  let picked = null;
  const color = $derived(fromHsv(hsv));
  const rgb = $derived([1, 3, 5].map((i) => parseInt(color.slice(i, i + 2), 16)));
  const hues = [0, 60, 120, 180, 240, 300, 360].map((h) => fromHsv({ h, s: 1, v: 1 })).join(', ');

  // What's typed in the hex field, as typed; the color takes it once it's
  // a whole #rrggbb (or rrggbb).
  // svelte-ignore state_referenced_locally
  let hexText = $state(initial.toUpperCase());
  let typingHex = false;
  $effect(() => {
    if (!typingHex) hexText = color.toUpperCase();
  });

  function typedHex(value) {
    hexText = value;
    const m = /^#?([0-9a-f]{6})$/i.exec(value.trim());
    if (m) {
      typingHex = true;
      hsv = toHsv(`#${m[1].toLowerCase()}`);
      queueMicrotask(() => (typingHex = false));
    }
  }

  function typedChannel(i, value) {
    // Cleared while typing: left alone, as the app does.
    if (String(value).trim() === '') return;
    const n = Math.round(Number(value));
    if (!Number.isFinite(n)) return;
    const next = [...rgb];
    next[i] = Math.max(0, Math.min(255, n));
    hsv = toHsv(`#${next.map((c) => c.toString(16).padStart(2, '0')).join('')}`);
  }
</script>

<Modal title={t('settingsAccentCustomTitle')} onClose={() => onPick(picked)}>
  {#snippet children()}
    <div class="preview">
      <span class="sample" style:background={color}></span>
      <span class="hex">{color.toUpperCase()}</span>
    </div>
    <label class="track">
      <span>{t('settingsHue')}</span>
      <input type="range" min="0" max="360" step="1" value={hsv.h} style:--track="linear-gradient(to right, {hues})"
        oninput={(e) => (hsv.h = Number(e.currentTarget.value))}>
    </label>
    <label class="track">
      <span>{t('settingsSaturation')}</span>
      <input type="range" min="0" max="1" step="0.005" value={hsv.s}
        style:--track="linear-gradient(to right, {fromHsv({ ...hsv, s: 0 })}, {fromHsv({ ...hsv, s: 1 })})"
        oninput={(e) => (hsv.s = Number(e.currentTarget.value))}>
    </label>
    <label class="track">
      <span>{t('settingsBrightness')}</span>
      <!-- Not much darker than a quarter: an accent has to show on dark. -->
      <input type="range" min="0" max="1" step="0.005" value={hsv.v}
        style:--track="linear-gradient(to right, #000000, {fromHsv({ ...hsv, v: 1 })})"
        oninput={(e) => {
          hsv.v = Math.max(0.25, Number(e.currentTarget.value));
          e.currentTarget.value = String(hsv.v);
        }}>
    </label>
    <div class="typed">
      <label class="field hexfield">
        <span>{t('settingsHex')}</span>
        <input type="text" value={hexText} maxlength="7" spellcheck="false" autocomplete="off" placeholder="#RRGGBB"
          oninput={(e) => typedHex(e.currentTarget.value)}>
      </label>
      <fieldset class="field">
        <legend>{t('settingsRgb')}</legend>
        <div class="channels">
          {#each ['R', 'G', 'B'] as name, i (name)}
            <label class="channel">
              <input type="number" min="0" max="255" step="1" value={rgb[i]} aria-label={name}
                oninput={(e) => typedChannel(i, e.currentTarget.value)}>
              <span>{name}</span>
            </label>
          {/each}
        </div>
      </fieldset>
    </div>
  {/snippet}
  {#snippet footer(close)}
    <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
    <button class="button primary" type="button" onclick={() => { picked = color; close(); }}>{t('settingsUseColor')}</button>
  {/snippet}
</Modal>

<style>
  .preview { display: flex; align-items: center; gap: var(--s3); }
  .sample { width: 44px; height: 44px; border-radius: var(--r-md); border: 1px solid var(--border); }
  .hex { font-family: var(--mono); font-size: var(--fs-body); font-weight: 600; }
  .track { display: flex; flex-direction: column; gap: 6px; font-size: var(--fs-meta); font-weight: 600; }
  .track input { appearance: none; width: 100%; height: 28px; margin: 0; background: transparent; cursor: pointer; }
  .track input::-webkit-slider-runnable-track { height: 12px; border-radius: var(--r-sm); background: var(--track); }
  .track input::-moz-range-track { height: 12px; border-radius: var(--r-sm); background: var(--track); }
  .track input::-webkit-slider-thumb { appearance: none; width: 20px; height: 20px; margin-top: -4px; border-radius: 50%;
    background: #fff; border: 0; box-shadow: var(--shadow-sm); }
  .track input::-moz-range-thumb { width: 20px; height: 20px; border-radius: 50%; background: #fff; border: 0;
    box-shadow: var(--shadow-sm); }
  .track input:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; border-radius: var(--r-sm); }
  .typed { display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, 1.4fr); gap: var(--s3); }
  .field { display: flex; flex-direction: column; gap: 6px; min-width: 0; margin: 0; padding: 0; border: 0; font-size: var(--fs-meta); font-weight: 600; }
  .field legend { padding: 0; margin-bottom: 6px; }
  .field input { width: 100%; min-width: 0; height: 40px; padding: 0 10px; border: 1px solid var(--border-strong); border-radius: var(--r-md);
    background: var(--field); color: var(--text); font: inherit; font-weight: 400; box-sizing: border-box; }
  .field input:focus-visible { outline: 2px solid var(--accent); outline-offset: 1px; }
  .hexfield input { font-family: var(--mono); letter-spacing: 0.04em; text-transform: uppercase; }
  .channels { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: var(--s2); }
  .channel { display: flex; flex-direction: column; align-items: center; gap: var(--s1); }
  .channel input { text-align: center; font-variant-numeric: tabular-nums; -moz-appearance: textfield; }
  .channel input::-webkit-inner-spin-button { display: none; }
  .channel span { font-size: var(--fs-caption); color: var(--text-3); }
  @media (max-width: 420px) { .typed { grid-template-columns: minmax(0, 1fr); } }
</style>
