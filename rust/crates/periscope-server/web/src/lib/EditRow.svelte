<!-- A row that opens its editor, as the app's settings rows on a phone
     (SettingsLink): its icon in a tile, what it is (and a line under it),
     the value now, and a chevron. -->
<script>
  import Icon from './Icon.svelte';

  let { icon, label, value = '', sub = '', onclick } = $props();
</script>

<button type="button" class="edit-row" {onclick}>
  <span class="tile" aria-hidden="true"><Icon name={icon} size={20} /></span>
  <span class="what"><span class="label">{label}</span>{#if sub}<span class="sub">{sub}</span>{/if}</span>
  {#if value}<span class="value">{value}</span>{/if}
  <span class="go" aria-hidden="true"><Icon name="caret-right" size={18} /></span>
</button>

<style>
  .edit-row { display: flex; align-items: center; gap: var(--s3); width: 100%; min-height: 56px; padding: var(--s3) var(--s4);
    border: 0; background: none; color: var(--text); font: inherit; text-align: left; cursor: pointer; }
  .edit-row:hover { background: var(--high); }
  .edit-row:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .tile { display: inline-flex; align-items: center; justify-content: center; width: 36px; height: 36px; flex: none;
    border-radius: var(--r-md); background: var(--high); color: var(--text-2); }
  .what { display: flex; flex-direction: column; gap: 2px; flex: 1 1 0; min-width: 0; }
  .label { font-size: var(--fs-body); }
  .sub { font-size: var(--fs-meta); color: var(--text-2); }
  .value { max-width: 45%; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; color: var(--text-2); }
  .go { display: inline-flex; color: var(--text-3); }
</style>
