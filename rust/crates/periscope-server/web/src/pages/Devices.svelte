<!-- The computers this person can reach. Empty until the first is added. -->
<script>
  import Icon from '../lib/Icon.svelte';
  import Logo from '../lib/Logo.svelte';

  let { user } = $props();
</script>

<div class="head">
  <div class="title">
    <h1>Devices</h1>
    <p class="muted">No computers yet.</p>
  </div>
  <button class="button primary" type="button" disabled title="Coming in the next step"><Icon name="plus" size={18} />Add Device</button>
</div>

<section class="empty">
  <Logo size={56} />
  <h2>No devices yet</h2>
  <p class="muted">
    Add a computer and it shows up here: its system, whether it's on, who's using it, and a Connect button that
    works from anywhere.
  </p>
</section>

<style>
  .head { display: flex; align-items: flex-end; justify-content: space-between; gap: 24px; margin-bottom: 28px; flex-wrap: wrap; }
  .title { display: flex; flex-direction: column; gap: 6px; }
  .empty { display: flex; flex-direction: column; align-items: center; gap: 14px; text-align: center; padding: 72px 24px;
    border: 1px solid var(--border); border-radius: 16px; background: var(--surface); }
  .empty p { max-width: 460px; }
</style>
