<!-- A small round logo for what a computer runs, as the app's OsBadge: the
     brand's glyph in its own color on a white disc with a soft shadow, so
     every brand color reads on any background or picture. Its name shows
     on hover. -->
<script>
  import { osLogo } from './os.js';
  import Icon from './Icon.svelte';
  let { id, kernel = null, name = '', size = 40 } = $props();
  const logo = $derived(osLogo(id, kernel));
</script>

<span class="badge" style:width="{size}px" style:height="{size}px" style:color={logo.color}
  title={name || undefined} role={name ? 'img' : undefined} aria-label={name || undefined} aria-hidden={name ? undefined : 'true'}>
  {#if logo.file}
    <span class="glyph" style="mask-image: url(/os/{logo.file}.svg); -webkit-mask-image: url(/os/{logo.file}.svg)"></span>
  {:else}
    <!-- The same glyphs as the app's badge: Windows, a router, a computer
         of no known system. -->
    <span class="drawn"><Icon name={logo.glyph === 'android' ? 'android-logo-fill' : logo.glyph === 'window' ? 'app-window' : logo.glyph === 'router' ? 'wifi-high-fill' : 'monitor'} size={Math.round(size * 0.62)} /></span>
  {/if}
</span>

<style>
  .badge { display: inline-flex; align-items: center; justify-content: center; flex-shrink: 0; border-radius: 50%; background: #fff;
    box-shadow: var(--shadow-sm); }
  .glyph { display: block; width: 62%; height: 62%; }
  .drawn { display: inline-flex; align-items: center; justify-content: center; }
  span.glyph { background: currentColor; mask-size: contain; mask-repeat: no-repeat; mask-position: center;
    -webkit-mask-size: contain; -webkit-mask-repeat: no-repeat; -webkit-mask-position: center; }
</style>
