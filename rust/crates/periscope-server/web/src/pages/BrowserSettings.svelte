<!-- Settings: how Periscope looks and works in this browser, as the app's
     Settings are for that device. Your account is under Account; the
     server's settings (admins) under Server. -->
<script>
  import AppearanceCard from '../lib/AppearanceCard.svelte';
</script>

<div class="head">
  <h1>Settings</h1>
  <p class="muted">How Periscope looks and works in this browser.</p>
</div>

<div class="cards">
  <AppearanceCard />
</div>

<style>
  .head { display: flex; flex-direction: column; gap: 6px; margin-bottom: 24px; }
  .cards { display: grid; grid-template-columns: minmax(0, 1fr); gap: 20px; max-width: 720px; }
</style>
