<!-- A person: their photo, or their initial on a quiet circle where they
     have none, the same everywhere a person shows (the app's PersonAvatar
     too). [picture]: when it was set, from the server; [id]: whose. -->
<script>
  let { name = '', id = null, picture = null, size = 36 } = $props();
  const initial = $derived((name || '?').slice(0, 1).toUpperCase());
  const src = $derived(picture && id != null ? `/api/people/${id}/picture?t=${picture}` : null);
  // The one that didn't load: a new photo (or person) is tried again.
  let failed = $state(null);
</script>

<span class="avatar" style:width="{size}px" style:height="{size}px" style:font-size="{Math.round(size * 0.4)}px" aria-hidden="true">
  {#if src && failed !== src}
    <img {src} alt="" loading="lazy" decoding="async" onerror={() => (failed = src)}>
  {:else}
    {initial}
  {/if}
</span>

<style>
  .avatar { display: inline-flex; align-items: center; justify-content: center; flex: none; border-radius: 50%; overflow: hidden;
    background: var(--high); color: var(--accent); font-weight: 600; line-height: 1; }
  img { width: 100%; height: 100%; object-fit: cover; }
</style>
