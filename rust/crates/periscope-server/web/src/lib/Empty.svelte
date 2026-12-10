<!-- Nothing here (yet), as the app's EmptyCard: an icon in a tile, a headline,
     what it means, and the next step if there is one. [icon] is an Icon
     name, or 'logo' for Periscope's mark. -->
<script>
  import Icon from './Icon.svelte';
  import Logo from './Logo.svelte';
  let { title, icon = 'logo', children, action, compact = false } = $props();
</script>

<section class="empty" class:compact>
  {#if icon === 'logo'}<Logo size={compact ? 36 : 48} />{:else}<span class="icon"><Icon name={icon} size={compact ? 20 : 24} /></span>{/if}
  <h2>{title}</h2>
  {#if children}<p>{@render children()}</p>{/if}
  {#if action}<div class="actions">{@render action()}</div>{/if}
</section>

<style>
  .empty { display: flex; flex-direction: column; align-items: center; text-align: center; gap: var(--s2); padding: var(--s7) var(--s5);
    border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); margin-top: var(--s2); }
  .empty.compact { padding: var(--s5) var(--s4); }
  /* The icon in a tile, as the app's EmptyCard. */
  .icon { display: inline-flex; align-items: center; justify-content: center; width: 48px; height: 48px; border-radius: var(--r-md);
    background: var(--high); color: var(--text-2); }
  .compact .icon { width: 40px; height: 40px; }
  h2 { margin: var(--s1) 0 0; font-size: var(--fs-name); font-weight: 600; letter-spacing: -0.1px; }
  .compact h2 { font-size: var(--fs-body); }
  p { margin: 0; max-width: 46ch; color: var(--text-2); font-size: var(--fs-body); }
  .actions { display: flex; flex-wrap: wrap; justify-content: center; gap: var(--s3); margin-top: var(--s2); }
</style>
