<!-- Settings > Appearance: how this page looks in this browser, as the
     app's Appearance settings. Each change shows at once. -->
<script>
  import CustomColorDialog from './CustomColorDialog.svelte';
  import { t } from './i18n.js';
  import Icon from './Icon.svelte';
  import RowTile from './RowTile.svelte';
  import { ACCENTS, appearance, chose, resolvedTheme, save } from './appearance.svelte.js';

  const themes = [{ value: 'system', label: t('settingsThemeSystem') }, { value: 'light', label: t('settingsThemeLight') }, { value: 'dark', label: t('settingsThemeDark') }];
  // A preset's name in the app's words, from its name in design/tokens.json
  // (the app's accentName).
  const ACCENT_NAMES = {
    Brass: t('settingsAccentDefault'), Mint: t('settingsAccentMint'), Blue: t('settingsAccentBlue'), Red: t('settingsAccentRed'),
    Purple: t('settingsAccentPurple'), Orange: t('settingsAccentOrange'), Teal: t('settingsAccentTeal'), Pink: t('settingsAccentPink'),
    Yellow: t('settingsAccentYellow'), Indigo: t('settingsAccentIndigo'), Lime: t('settingsAccentLime'), Rose: t('settingsAccentRose'),
    Cyan: t('settingsAccentCyan'), Graphite: t('settingsAccentGraphite'),
  };
  const accentName = (name) => ACCENT_NAMES[name] ?? name;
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

  // Arrow keys move between the themes and pick, as a radio group's do.
  function themeKey(e) {
    const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
    if (!step) return;
    e.preventDefault();
    const group = e.currentTarget;
    const at = themes.findIndex((th) => th.value === appearance.theme);
    set('theme', themes[(at + step + themes.length) % themes.length].value);
    requestAnimationFrame(() => group.querySelector('[aria-checked="true"]')?.focus());
  }

  // Arrow keys move between the colors and pick, as a radio group's do (the
  // app's swatches are the same choices).
  function swatchKey(e) {
    const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
    // Only among the colors: the Custom Color button beside them isn't one.
    if (!step || e.target.getAttribute('role') !== 'radio') return;
    const all = [...e.currentTarget.querySelectorAll('[role="radio"]')];
    const at = all.findIndex((b) => b.getAttribute('aria-checked') === 'true');
    const next = all[(at + step + all.length) % all.length];
    if (!next) return;
    e.preventDefault();
    next.click();
    requestAnimationFrame(() => e.target.closest('[role="radiogroup"]')?.querySelector('[aria-checked="true"]')?.focus());
  }
</script>

<section class="card panel">
  <h2>{t('settingsAppearance')}</h2>
  <p class="muted">{t('settingsAppearanceFollowsWeb')}</p>

  <!-- A miniature of the page in each theme, to choose by sight, as the
       app's (settings_screen.dart _ThemeTile); System split corner to corner. -->
  <div class="setting column">
    <span class="label" id="theme-label">{t('settingsTheme')}</span>
    <div class="themes" role="radiogroup" aria-labelledby="theme-label" tabindex="-1" onkeydown={themeKey}>
      {#each themes as th (th.value)}
        {@const on = appearance.theme === th.value}
        <button type="button" role="radio" class="theme" class:on aria-checked={on} tabindex={on ? 0 : -1}
          aria-label={t('settingsThemeChoice', { name: th.label })} onclick={() => set('theme', th.value)}>
          <span class="frame" aria-hidden="true">
            {#each th.value === 'system' ? ['light', 'dark'] : [th.value] as look (look)}
              <span class="mini" class:half={th.value === 'system' && look === 'dark'} data-preview={look}>
                <span class="top"><span class="logo"></span><span class="bar title"></span></span>
                <span class="row"><span class="dot online"></span><span class="bar"></span></span>
                <span class="row"><span class="dot asleep"></span><span class="bar"></span></span>
                <span class="go"></span>
              </span>
            {/each}
          </span>
          <span class="name">{th.label}</span>
        </button>
      {/each}
    </div>
  </div>

  <!-- Pure Black under Theme, which it belongs to, as the app's. -->
  <label class="setting tiled">
    <RowTile icon="circle-half" />
    <span class="what"><span class="label">{t('settingsPureBlack')}</span>
      <span class="hint">{t('settingsPureBlackBody')}</span></span>
    <input type="checkbox" role="switch" class="switch" checked={appearance.black} disabled={!dark}
      onchange={(e) => set('black', e.currentTarget.checked)}>
  </label>

  <div class="setting column">
    <span class="label" id="accent-label">{t('settingsAccent')}</span>
    <div class="swatches" role="radiogroup" aria-labelledby="accent-label" tabindex="-1" onkeydown={swatchKey}>
      {#each ACCENTS as [hex, name], i (hex)}
        <button type="button" role="radio" class="swatch" class:on={accent === hex} aria-checked={accent === hex} tabindex={accent === hex ? 0 : -1}
          title={accentName(name)} aria-label={accentName(name)} style:--swatch={hex} style:--mark={onSwatch(hex)}
          onclick={() => set('accent', i === 0 ? null : hex)}>{#if accent === hex}<Icon name="check" size={18} />{/if}</button>
      {/each}
      {#if custom}
        <button type="button" role="radio" class="swatch on" aria-checked="true" tabindex="0" title={t('settingsAccentCustom')}
          aria-label={t('settingsAccentCustom')} style:--swatch={accent} style:--mark={onSwatch(accent)}
          onclick={() => (picking = true)}><Icon name="check" size={18} /></button>
      {/if}
      <!-- Any color, by hue, saturation and brightness. -->
      <button type="button" class="swatch rainbow" title={t('settingsAccentCustom')} aria-label={t('settingsAccentCustom')} aria-haspopup="dialog"
        onclick={() => (picking = true)}><Icon name="eyedropper" size={18} /></button>
    </div>
    <span class="hint">{t('settingsAccentFooter')}</span>
  </div>

  <div class="setting tiled">
    <RowTile icon="text-h" />
    <label class="label" for="text-size">{t('settingsTextSize')}</label>
    <div class="slider">
      <input id="text-size" type="range" min="0.85" max="1.3" step="0.05" value={appearance.scale}
        onchange={(e) => set('scale', Number(e.currentTarget.value))}>
      <span class="value">{Math.round(appearance.scale * 100)}%</span>
    </div>
  </div>

  <label class="setting tiled">
    <RowTile icon="arrows-in-line-vertical" />
    <span class="what"><span class="label">{t('settingsCompact')}</span>
      <span class="hint">{t('settingsCompactBody')}</span></span>
    <input type="checkbox" role="switch" class="switch" checked={appearance.compact} onchange={(e) => set('compact', e.currentTarget.checked)}>
  </label>

  <label class="setting tiled">
    <RowTile icon="wave-sine" />
    <span class="what"><span class="label">{t('settingsReduceMotion')}</span>
      <span class="hint">{t('settingsReduceMotionBody')}</span></span>
    <input type="checkbox" role="switch" class="switch" checked={appearance.calm} onchange={(e) => set('calm', e.currentTarget.checked)}>
  </label>
</section>

{#if picking}
  <CustomColorDialog initial={accent} onPick={(hex) => { picking = false; if (hex) set('accent', hex === ACCENTS[0][0] ? null : hex); }} />
{/if}

<style>
  .setting { display: flex; align-items: center; justify-content: space-between; gap: var(--s4); flex-wrap: wrap; }
  .setting.column { flex-direction: column; align-items: flex-start; gap: 10px; }
  .what { display: flex; flex-direction: column; gap: 2px; flex: 1 1 0; min-width: 0; }
  .label { font-weight: 600; }
  .hint { font-size: var(--fs-meta); color: var(--text-3); }
  .themes { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: var(--s3); width: 100%; max-width: 480px; }
  .theme { display: flex; flex-direction: column; align-items: stretch; gap: var(--s2); padding: 0; border: 0; background: none;
    color: var(--text-2); font: inherit; font-size: var(--fs-body); font-weight: 600; cursor: pointer; }
  .theme.on { color: var(--accent); }
  .frame { position: relative; display: block; height: 96px; border: 1px solid var(--border); border-radius: var(--r-md); overflow: hidden;
    transition: border-color var(--quick) var(--ease), border-width var(--quick) var(--ease); }
  @media (prefers-reduced-motion: reduce) { .frame, .swatch { transition: none; } }
  .theme:hover .frame { border-color: var(--border-hover); }
  .theme.on .frame { border: 2px solid var(--accent); }
  .theme:focus-visible { outline: none; }
  .theme:focus-visible .frame { outline: 2px solid var(--accent); outline-offset: 2px; }
  .mini { position: absolute; inset: 0; display: flex; flex-direction: column; gap: 4px; padding: 8px; background: var(--canvas); }
  /* System: dark from corner to corner over light. */
  .mini.half { clip-path: polygon(100% 0, 100% 100%, 0 100%); }
  .top { display: flex; align-items: center; gap: 5px; margin-bottom: 4px; }
  .logo { width: 12px; height: 12px; border-radius: 3px; background: linear-gradient(135deg, var(--accent-fill), var(--alt)); }
  .bar { width: 26px; height: 5px; border-radius: 3px; background: color-mix(in srgb, var(--text-2) 50%, transparent); }
  .bar.title { width: 30px; background: color-mix(in srgb, var(--text) 70%, transparent); }
  .row { display: flex; align-items: center; gap: 4px; height: 16px; padding-left: 5px; border-radius: 4px; background: var(--surface); border: 1px solid var(--border); }
  .dot { width: 5px; height: 5px; border-radius: 50%; }
  .dot.online { background: var(--online); }
  .dot.asleep { background: var(--asleep); }
  .go { align-self: flex-end; width: 22px; height: 8px; margin-top: auto; border-radius: 3px; background: var(--accent-fill); }
  .name { text-align: center; }
  .swatches { display: flex; flex-wrap: wrap; gap: var(--s3); }
  .swatch { display: inline-flex; align-items: center; justify-content: center; width: 38px; height: 38px; padding: 3px;
    border-radius: 50%; border: 2px solid transparent; background: var(--swatch) content-box; color: var(--mark);
    cursor: pointer; transition: border-color var(--quick) var(--ease); }
  /* Full height where it's tapped, as the app's swatches (after the rule
     above, or it's undone). */
  @media (pointer: coarse) { .swatch { width: var(--min-tap); height: var(--min-tap); padding: 6px; } }
  .swatch.on { border-color: var(--text); }
  .swatch :global(svg) { stroke-width: 2.4; }
  .rainbow { color: #fff; background: conic-gradient(from 90deg, #ff5e5e, #ffd447, #5ee07a, #45d6c6, #5a8cff, #d55eff, #ff5e5e) content-box; }
  .slider { display: flex; align-items: center; gap: var(--s3); }
  .slider input { width: 180px; accent-color: var(--accent); }
  .value { min-width: 44px; text-align: right; font-variant-numeric: tabular-nums; color: var(--text-2); }
  .switch { appearance: none; position: relative; width: 44px; height: 26px; flex: none; margin: 0; border-radius: var(--r-md);
    background: var(--border-strong); cursor: pointer; transition: background var(--quick); }
  .switch::before { content: ''; position: absolute; top: 3px; left: 3px; width: 20px; height: 20px; border-radius: 50%;
    background: #fff; transition: transform var(--quick); }
  .switch:checked { background: var(--accent-fill); }
  .switch:checked::before { transform: translateX(18px); background: var(--on-accent); }
  .switch:disabled { opacity: 0.4; cursor: default; }
  .switch:focus-visible, .swatch:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
</style>
