<!-- A page's header, the same on every page and as the app's PageHeader
     (lib/core/widgets/page_parts.dart): a way back above the title where
     it's a sub-page ("← Computers"), the title, a muted line under it, and
     the page's main actions on the right (labeled; the page passes icons
     only where a phone is short of room). [leading]: before the title (a
     person's picture), as the app's. [below]: what stays with the
     header while the page loads or fails (its search and filters). -->
<script>
  import Icon from './Icon.svelte';

  let { title, intro = '', back = null, backHref = '#', onBack = null, actions, below, children, leading } = $props();

  function goBack(e) {
    e.preventDefault();
    onBack?.();
  }
</script>

<header class="page-head">
  {#if back}
    <a class="back tall-hit" href={backHref} onclick={goBack}><Icon name="arrow-left" size={18} />{back}</a>
  {/if}
  <div class="row" class:led={leading}>
    {#if leading}<div class="leading">{@render leading()}</div>{/if}
    <div class="title">
      {#if children}{@render children()}{:else}<h1>{title}</h1>{/if}
      {#if intro}<p class="muted">{intro}</p>{/if}
    </div>
    {#if actions}<div class="actions">{@render actions()}</div>{/if}
  </div>
  {#if below}<div class="below">{@render below()}</div>{/if}
</header>

<style>
  .page-head { display: flex; flex-direction: column; margin-bottom: var(--s5); min-width: 0; }
  .back { align-self: flex-start; display: inline-flex; align-items: center; gap: 6px; margin-bottom: var(--s3); color: var(--text-2); text-decoration: none;
    font-weight: 500; }
  .back:hover { color: var(--accent); }
  .row { display: flex; align-items: flex-end; justify-content: space-between; gap: var(--s4) var(--s5); flex-wrap: wrap; min-width: 0; }
  .title { display: flex; flex-direction: column; gap: 6px; min-width: 0; flex: 1 1 260px; }
  .actions { display: flex; align-items: center; gap: var(--s2); flex-wrap: wrap; }
  /* Before the title (a person's picture): the row centers on it. */
  .row.led { align-items: center; }
  .leading { display: flex; flex: none; }
  .below { margin-top: var(--s4); min-width: 0; }
  /* A phone: the actions stay on the title's line, as icons where the page
     gives them none. */
  @media (max-width: 760px) {
    .row { flex-wrap: nowrap; align-items: flex-start; }
    .title { flex-basis: auto; }
    .actions { flex-wrap: nowrap; padding-top: 0; }
    .actions :global(.button.label-wide .label) { display: none; }
    .actions :global(.button.label-wide) { width: var(--min-tap); padding: 0; }
  }
</style>
