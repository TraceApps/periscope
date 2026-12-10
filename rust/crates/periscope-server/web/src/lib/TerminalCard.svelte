<!-- Terminal: as the app's Terminal settings (settings_screen.dart), for
     this browser: Snippets, the colors, and the text size, changed here
     before a session too (terminal-prefs.svelte.js). -->
<script>
  import Icon from './Icon.svelte';
  import RowTile from './RowTile.svelte';
  import SnippetsDialog from './SnippetsDialog.svelte';
  import TerminalSample from './TerminalSample.svelte';
  import { t } from './i18n.js';
  import { snippets } from './snippets.svelte.js';
  import { THEMES, themeFor, pageAccent } from './terminal-themes.js';
  import { terminalPrefs, setTerminalFont, setTerminalTheme } from './terminal-prefs.svelte.js';
  import { appearance } from './appearance.svelte.js';

  let managing = $state(false);
  // The page's accent, again whenever it's changed (on this same page, in
  // Appearance), so Periscope's cursor follows it as the app's sample does.
  const accent = $derived.by(() => {
    void appearance.accent;
    void appearance.theme;
    return pageAccent();
  });
</script>

<section class="card panel" aria-labelledby="terminal-settings">
  <h2 id="terminal-settings">{t('settingsTerminal')}</h2>

  <button class="setting link tiled" type="button" onclick={() => (managing = true)}>
    <RowTile icon="notepad" />
    <span class="what"><span class="label">{t('settingsSnippets')}</span>
      <span class="hint">{t('settingsSnippetsBody')}</span></span>
    <span class="value">{snippets.list.length}</span>
    <Icon name="caret-right" size={18} />
  </button>

  <h3 id="terminal-colors">{t('settingsColors')}</h3>
  <div class="themes" role="radiogroup" aria-labelledby="terminal-colors">
    {#each Object.entries(THEMES) as [key, theme] (key)}
      <button class="theme" class:on={terminalPrefs.theme === key} type="button" role="radio" aria-checked={terminalPrefs.theme === key}
        onclick={() => setTerminalTheme(key)}>
        <TerminalSample theme={themeFor(key, accent)} selected={terminalPrefs.theme === key} />
        <span class="name">{theme.name}</span>
      </button>
    {/each}
  </div>

  <h3>{t('settingsText')}</h3>
  <div class="setting tiled">
    <RowTile icon="text-h" />
    <label class="label" for="terminal-font">{t('settingsFontSize')}</label>
    <div class="slider">
      <input id="terminal-font" type="range" min="8" max="24" step="1" value={terminalPrefs.font}
        oninput={(e) => setTerminalFont(e.currentTarget.value)}>
      <span class="value">{terminalPrefs.font} pt</span>
    </div>
  </div>
  <TerminalSample theme={themeFor(terminalPrefs.theme, accent)} size={terminalPrefs.font} />
  <p class="hint">{t('settingsTerminalFooter')}</p>
</section>

{#if managing}
  <SnippetsDialog onClose={() => (managing = false)} />
{/if}

<style>
  h3 { margin: var(--s2) 0 0; font-size: var(--fs-body); }
  .setting { display: flex; align-items: center; justify-content: space-between; gap: var(--s4); flex-wrap: wrap; }
  .link { width: 100%; padding: 0; border: 0; background: none; color: inherit; font: inherit; text-align: left; cursor: pointer; flex-wrap: nowrap; }
  .link:focus-visible { outline: 2px solid var(--accent); outline-offset: 4px; border-radius: var(--r-sm); }
  .what { display: flex; flex-direction: column; gap: 2px; flex: 1 1 0; min-width: 0; }
  .label { font-weight: 600; }
  .hint { margin: 0; font-size: var(--fs-meta); color: var(--text-3); }
  .value { min-width: 44px; text-align: right; font-variant-numeric: tabular-nums; color: var(--text-2); }
  .themes { display: grid; grid-template-columns: repeat(auto-fill, minmax(160px, 1fr)); gap: var(--s3); }
  .theme { display: flex; flex-direction: column; gap: 6px; padding: 0; border: 0; background: none; color: var(--text-2); font: inherit; text-align: left; cursor: pointer; min-width: 0; }
  .theme.on .name { color: var(--accent); font-weight: 600; }
  .theme:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; border-radius: var(--r-md); }
  .name { font-size: var(--fs-meta); }
  .slider { display: flex; align-items: center; gap: var(--s3); }
  .slider input { width: 180px; accent-color: var(--accent); }
</style>
