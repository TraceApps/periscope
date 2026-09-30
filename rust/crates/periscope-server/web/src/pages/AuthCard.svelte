<!-- The centred card the setup and sign-in pages share. -->
<script>
  import Logo from '../lib/Logo.svelte';
  let { title, lead, children } = $props();
</script>

<div class="page">
  <div class="brand"><Logo size={32} /><span>Periscope</span></div>
  <main class="card">
    <div class="head">
      <h1>{title}</h1>
      {#if lead}<p class="muted">{lead}</p>{/if}
    </div>
    {@render children?.()}
  </main>
</div>

<style>
  .page { min-height: 100%; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 28px; padding: 40px 16px; }
  .brand { display: flex; align-items: center; gap: 10px; font-size: 20px; font-weight: 700; }
  .card { width: min(440px, 100%); padding: 32px; border-radius: 20px; background: var(--surface); border: 1px solid var(--border); display: flex; flex-direction: column; gap: 22px; }
  .head { display: flex; flex-direction: column; gap: 8px; }
</style>
