<!-- A system's logo on its brand colour, as the app's host cards show it. -->
<script>
  import { osLogo } from './os.js';
  let { id, size = 40 } = $props();
  const logo = $derived(osLogo(id));
</script>

<span class="tile" style="width: {size}px; height: {size}px; background: {logo.color}">
  {#if logo.file}
    <span class="glyph" style="mask-image: url(/os/{logo.file}.svg); -webkit-mask-image: url(/os/{logo.file}.svg)"></span>
  {:else}
    <svg width="55%" height="55%" viewBox="0 0 24 24" fill="#fff" aria-hidden="true"><path d="M3 5.5l7.5-1v7H3zm8.5-1.2L21 3v8.5h-9.5zM3 12.5h7.5v7L3 18.5zm8.5 0H21V21l-9.5-1.3z" /></svg>
  {/if}
</span>

<style>
  .tile { border-radius: 10px; display: inline-flex; align-items: center; justify-content: center; flex-shrink: 0; }
  .glyph { width: 55%; height: 55%; background: #fff; mask-size: contain; mask-repeat: no-repeat; mask-position: center;
    -webkit-mask-size: contain; -webkit-mask-repeat: no-repeat; -webkit-mask-position: center; }
</style>
