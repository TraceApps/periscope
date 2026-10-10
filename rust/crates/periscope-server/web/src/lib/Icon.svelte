<!-- An icon, drawn in the text's color: Phosphor (MIT), the same glyph per
     concept as the app's (design/web-icons.json, written into icons.g.js
     by tool/icons.py). A favorite's star is the Fill style. -->
<script>
  import { ICONS } from './icons.g.js';
  let { name, size = 20 } = $props();
</script>

<svg width={size} height={size} viewBox="0 0 256 256" fill="currentColor" aria-hidden="true">
  <!-- Generated from Phosphor's own files, never from anything a person typed. -->
  {@html ICONS[name] ?? ''}
</svg>

<style>
  svg { flex: none; display: inline-block; }
</style>
