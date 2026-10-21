// The terminal color schemes, the same seven as the app's Settings > Terminal
// (lib/features/terminal/terminal_themes.dart), as xterm.js themes.
export const THEMES = {
  periscope: { name: 'Periscope', theme: { background: '#121417', foreground: '#eceae4', cursor: '#e2b451', cursorAccent: '#121417', selectionBackground: '#e2b45144', black: '#1b222c', red: '#ff6b6b', green: '#3ddc84', yellow: '#f5b84b', blue: '#5aa9ff', magenta: '#c792ea', cyan: '#45d6c6', white: '#d9e1ea', brightBlack: '#4a5566', brightRed: '#ff8a8a', brightGreen: '#6beba3', brightYellow: '#ffd27a', brightBlue: '#84c1ff', brightMagenta: '#ddb3f5', brightCyan: '#7ae8db', brightWhite: '#ffffff' } },
  midnight: { name: 'Midnight', theme: { background: '#000000', foreground: '#cccccc', cursor: '#ffffff', cursorAccent: '#000000', selectionBackground: '#ffffff55', black: '#000000', red: '#cd3131', green: '#0dbc79', yellow: '#e5e510', blue: '#2472c8', magenta: '#bc3fbc', cyan: '#11a8cd', white: '#e5e5e5', brightBlack: '#666666', brightRed: '#f14c4c', brightGreen: '#23d18b', brightYellow: '#f5f543', brightBlue: '#3b8eea', brightMagenta: '#d670d6', brightCyan: '#29b8db', brightWhite: '#ffffff' } },
  solarizedDark: { name: 'Solarized Dark', theme: { background: '#002b36', foreground: '#839496', cursor: '#93a1a1', cursorAccent: '#002b36', selectionBackground: '#93a1a155', black: '#073642', red: '#dc322f', green: '#859900', yellow: '#b58900', blue: '#268bd2', magenta: '#d33682', cyan: '#2aa198', white: '#eee8d5', brightBlack: '#002b36', brightRed: '#cb4b16', brightGreen: '#586e75', brightYellow: '#657b83', brightBlue: '#839496', brightMagenta: '#6c71c4', brightCyan: '#93a1a1', brightWhite: '#fdf6e3' } },
  solarizedLight: { name: 'Solarized Light', theme: { background: '#fdf6e3', foreground: '#657b83', cursor: '#586e75', cursorAccent: '#fdf6e3', selectionBackground: '#586e7555', black: '#073642', red: '#dc322f', green: '#859900', yellow: '#b58900', blue: '#268bd2', magenta: '#d33682', cyan: '#2aa198', white: '#eee8d5', brightBlack: '#002b36', brightRed: '#cb4b16', brightGreen: '#586e75', brightYellow: '#657b83', brightBlue: '#839496', brightMagenta: '#6c71c4', brightCyan: '#93a1a1', brightWhite: '#fdf6e3' } },
  gruvbox: { name: 'Gruvbox', theme: { background: '#282828', foreground: '#ebdbb2', cursor: '#ebdbb2', cursorAccent: '#282828', selectionBackground: '#ebdbb255', black: '#282828', red: '#cc241d', green: '#98971a', yellow: '#d79921', blue: '#458588', magenta: '#b16286', cyan: '#689d6a', white: '#a89984', brightBlack: '#928374', brightRed: '#fb4934', brightGreen: '#b8bb26', brightYellow: '#fabd2f', brightBlue: '#83a598', brightMagenta: '#d3869b', brightCyan: '#8ec07c', brightWhite: '#ebdbb2' } },
  nord: { name: 'Nord', theme: { background: '#2e3440', foreground: '#d8dee9', cursor: '#d8dee9', cursorAccent: '#2e3440', selectionBackground: '#d8dee955', black: '#3b4252', red: '#bf616a', green: '#a3be8c', yellow: '#ebcb8b', blue: '#81a1c1', magenta: '#b48ead', cyan: '#88c0d0', white: '#e5e9f0', brightBlack: '#4c566a', brightRed: '#bf616a', brightGreen: '#a3be8c', brightYellow: '#ebcb8b', brightBlue: '#81a1c1', brightMagenta: '#b48ead', brightCyan: '#8fbcbb', brightWhite: '#eceff4' } },
  paper: { name: 'Paper', theme: { background: '#fafaf7', foreground: '#2b2b2b', cursor: '#7c5a0c', cursorAccent: '#fafaf7', selectionBackground: '#7c5a0c33', black: '#2b2b2b', red: '#c0392b', green: '#1e8449', yellow: '#b7950b', blue: '#1f618d', magenta: '#7d3c98', cyan: '#0b9484', white: '#bdbdbd', brightBlack: '#7f7f7f', brightRed: '#e74c3c', brightGreen: '#27ae60', brightYellow: '#d4ac0d', brightBlue: '#2e86c1', brightMagenta: '#9b59b6', brightCyan: '#17a589', brightWhite: '#2b2b2b' } },
};
export const DEFAULT_THEME = 'periscope';

/** [key]'s colors, Periscope's own cursor in [accent] (the page's accent,
 *  as the app's terminalColors follows the app's). */
export function themeFor(key, accent = null) {
  const theme = (THEMES[key] ?? THEMES[DEFAULT_THEME]).theme;
  return key === 'periscope' && accent ? { ...theme, cursor: accent } : theme;
}

/** The page's accent as it is now (a custom one included). */
export function pageAccent() {
  if (typeof document === 'undefined') return null;
  return getComputedStyle(document.documentElement).getPropertyValue('--accent').trim() || null;
}
