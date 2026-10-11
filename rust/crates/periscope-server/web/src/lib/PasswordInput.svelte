<!-- A password field with an eye to show what's typed, and hide it again. -->
<script>
  import Icon from './Icon.svelte';

  let { id, value = $bindable(''), autocomplete, minlength, placeholder, required = false, disabled = false } = $props();
  let shown = $state(false);
</script>

<div class="wrap">
  <input {id} type={shown ? 'text' : 'password'} bind:value {autocomplete} {minlength} {placeholder} {required} {disabled}
    autocapitalize="off" autocorrect="off" spellcheck="false">
  <button type="button" class="eye" aria-label={shown ? 'Hide Password' : 'Show Password'}
    aria-pressed={shown} title={shown ? 'Hide Password' : 'Show Password'} {disabled} onclick={() => (shown = !shown)}>
    <Icon name={shown ? 'eye-slash' : 'eye'} size={20} />
  </button>
</div>

<style>
  .wrap { position: relative; display: flex; }
  .wrap { width: 100%; }
  .wrap input { flex-grow: 1; min-width: 0; width: 100%; padding-right: 48px; }
  .eye { position: absolute; top: 50%; right: 4px; transform: translateY(-50%); display: inline-flex; padding: 9px;
    border: 0; border-radius: var(--r-sm); background: transparent; color: var(--text-3); cursor: pointer; }
  .eye:hover { color: var(--text); }
  .eye:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
</style>
