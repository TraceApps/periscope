<!-- A small round logo for what a computer runs, as the app's OsBadge: the
     brand's glyph in its own color on a white disc with a soft shadow, so
     every brand color reads on any background or picture. Its name shows
     on hover. -->
<script>
  import { osLogo } from './os.js';
  let { id, kernel = null, name = '', size = 40 } = $props();
  const logo = $derived(osLogo(id, kernel));
</script>

<span class="badge" style:width="{size}px" style:height="{size}px" style:color={logo.color}
  title={name || undefined} role={name ? 'img' : undefined} aria-label={name || undefined} aria-hidden={name ? undefined : 'true'}>
  {#if logo.file}
    <span class="glyph" style="mask-image: url(/os/{logo.file}.svg); -webkit-mask-image: url(/os/{logo.file}.svg)"></span>
  {:else}
    <svg class="glyph" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
      {#if logo.glyph === 'window'}
        <path fill-rule="evenodd" d="M4 3h16a1 1 0 0 1 1 1v16a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1zm1 2v6h6V5H5zm8 0v6h6V5h-6zm-8 8v6h6v-6H5zm8 0v6h6v-6h-6z" />
      {:else if logo.glyph === 'router'}
        <path d="M20.2 5.9l.8-.8C19.6 3.7 17.8 3 16 3s-3.6.7-5 2.1l.8.8C13 4.8 14.5 4.2 16 4.2s3 .6 4.2 1.7zm-.9.8c-.9-.9-2.1-1.4-3.3-1.4s-2.4.5-3.3 1.4l.8.8c.7-.7 1.6-1 2.5-1s1.8.3 2.5 1l.8-.8zM19 13h-2V9h-2v4H5c-1.1 0-2 .9-2 2v4c0 1.1.9 2 2 2h14c1.1 0 2-.9 2-2v-4c0-1.1-.9-2-2-2zM8 18H6v-2h2v2zm3.5 0h-2v-2h2v2zm3.5 0h-2v-2h2v2z" />
      {:else}
        <path fill-rule="evenodd" d="M20 18c1.1 0 2-.9 2-2V6c0-1.1-.9-2-2-2H4c-1.1 0-2 .9-2 2v10c0 1.1.9 2 2 2H0v2h24v-2h-4zM4 6h16v10H4V6z" />
      {/if}
    </svg>
  {/if}
</span>

<style>
  .badge { display: inline-flex; align-items: center; justify-content: center; flex-shrink: 0; border-radius: 50%; background: #fff;
    box-shadow: 0 1px 4px rgb(0 0 0 / 0.35); }
  .glyph { display: block; width: 62%; height: 62%; }
  span.glyph { background: currentColor; mask-size: contain; mask-repeat: no-repeat; mask-position: center;
    -webkit-mask-size: contain; -webkit-mask-repeat: no-repeat; -webkit-mask-position: center; }
</style>
