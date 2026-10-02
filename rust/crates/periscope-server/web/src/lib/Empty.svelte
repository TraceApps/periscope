<!-- Nothing here yet: what this is, said kindly, and the next step. -->
<script>
  import Logo from './Logo.svelte';
  let { title, children, action } = $props();
</script>

<section class="empty">
  <Logo size={48} />
  <h2>{title}</h2>
  <p class="muted">{@render children?.()}</p>
  {@render action?.()}
</section>

<style>
  .empty { display: flex; flex-direction: column; align-items: center; text-align: center; gap: 10px; padding: 48px 20px;
    border: 1px dashed var(--border-strong); border-radius: 14px; margin-top: 8px; }
  h2 { margin: 6px 0 0; font-size: 18px; }
  p { margin: 0; max-width: 46ch; }
</style>
