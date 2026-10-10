<!-- Picks any color by hue, saturation and brightness, as the app's Custom
     Accent dialog does. onPick gets the color (#rrggbb), or nothing when
     it's canceled. -->
<script>
  import Modal from './Modal.svelte';
  import { fromHsv, toHsv } from './appearance.svelte.js';

  let { initial, onPick } = $props();

  // Where it starts; the dialog is made afresh each time it opens.
  // svelte-ignore state_referenced_locally
  let hsv = $state(toHsv(initial));
  let picked = null;
  const color = $derived(fromHsv(hsv));
  const hues = [0, 60, 120, 180, 240, 300, 360].map((h) => fromHsv({ h, s: 1, v: 1 })).join(', ');
</script>

<Modal title="Custom Accent" onClose={() => onPick(picked)}>
  {#snippet children()}
    <div class="preview">
      <span class="sample" style:background={color}></span>
      <span class="hex">{color.toUpperCase()}</span>
    </div>
    <label class="track">
      <span>Hue</span>
      <input type="range" min="0" max="360" step="1" value={hsv.h} style:--track="linear-gradient(to right, {hues})"
        oninput={(e) => (hsv.h = Number(e.currentTarget.value))}>
    </label>
    <label class="track">
      <span>Saturation</span>
      <input type="range" min="0" max="1" step="0.005" value={hsv.s}
        style:--track="linear-gradient(to right, {fromHsv({ ...hsv, s: 0 })}, {fromHsv({ ...hsv, s: 1 })})"
        oninput={(e) => (hsv.s = Number(e.currentTarget.value))}>
    </label>
    <label class="track">
      <span>Brightness</span>
      <!-- Not much darker than a quarter: an accent has to show on dark. -->
      <input type="range" min="0" max="1" step="0.005" value={hsv.v}
        style:--track="linear-gradient(to right, #000000, {fromHsv({ ...hsv, v: 1 })})"
        oninput={(e) => {
          hsv.v = Math.max(0.25, Number(e.currentTarget.value));
          e.currentTarget.value = String(hsv.v);
        }}>
    </label>
  {/snippet}
  {#snippet footer(close)}
    <button class="button text" type="button" onclick={close}>Cancel</button>
    <button class="button primary" type="button" onclick={() => { picked = color; close(); }}>Use Color</button>
  {/snippet}
</Modal>

<style>
  .preview { display: flex; align-items: center; gap: 12px; }
  .sample { width: 44px; height: 44px; border-radius: var(--r-md); border: 1px solid var(--border); }
  .hex { font-family: var(--mono); font-size: 15px; font-weight: 600; }
  .track { display: flex; flex-direction: column; gap: 6px; font-size: 13px; font-weight: 600; }
  .track input { appearance: none; width: 100%; height: 28px; margin: 0; background: transparent; cursor: pointer; }
  .track input::-webkit-slider-runnable-track { height: 12px; border-radius: var(--r-sm); background: var(--track); }
  .track input::-moz-range-track { height: 12px; border-radius: var(--r-sm); background: var(--track); }
  .track input::-webkit-slider-thumb { appearance: none; width: 20px; height: 20px; margin-top: -4px; border-radius: 50%;
    background: #fff; border: 0; box-shadow: 0 1px 4px rgb(0 0 0 / 0.45); }
  .track input::-moz-range-thumb { width: 20px; height: 20px; border-radius: 50%; background: #fff; border: 0;
    box-shadow: 0 1px 4px rgb(0 0 0 / 0.45); }
  .track input:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; border-radius: var(--r-sm); }
</style>
