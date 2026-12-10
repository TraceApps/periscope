<!-- Text to copy: a read-only field and a quiet Copy button (text, as the
     app's: one primary button per view) that says when it did. -->
<script>
  import Icon from './Icon.svelte';
  import { t } from './i18n.js';
  let { value, label } = $props();
  let copied = $state(false);
  const id = `copy-${Math.random().toString(36).slice(2)}`;

  async function copy() {
    try {
      await navigator.clipboard.writeText(value);
    } catch {
      const field = document.getElementById(id);
      field.select();
      document.execCommand('copy');
    }
    copied = true;
    setTimeout(() => (copied = false), 1600);
  }
</script>

<div class="field">
  <label for={id}>{label}</label>
  <div class="row">
    <input {id} readonly {value} class="mono" onfocus={(e) => e.target.select()}>
    <button type="button" class="button text" onclick={copy}><Icon name={copied ? 'check-circle' : 'copy'} size={18} />{copied ? t('wakeDetailsCopied') : t('manageCopy')}</button>
  </div>
</div>

<style>
  .row { display: flex; gap: var(--s2); }
  .row input { flex-grow: 1; min-width: 0; }
  .mono { font-family: var(--mono); font-size: var(--fs-meta); }
  .row .button { flex: none; }
</style>
