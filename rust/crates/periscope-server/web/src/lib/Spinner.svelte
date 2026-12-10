<!-- Something on its way: the accent spinner and what it's waiting for. -->
<script>
  import { t } from './i18n.js';
  let { label = t('commonLoading'), small = false, center = false } = $props();
</script>

<div class="loading" class:center role="status">
  <span class="spinner" class:small aria-hidden="true"></span>
  <span class="label">{label}</span>
</div>

<style>
  .loading { display: flex; align-items: center; gap: 10px; color: var(--text-2); font-size: var(--fs-body); }
  .loading.center { justify-content: center; padding: 40px var(--s4); }
</style>
