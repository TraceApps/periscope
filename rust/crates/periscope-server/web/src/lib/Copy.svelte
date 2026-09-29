<!-- Text to copy: a read-only field and a Copy button that says when it did. -->
<script>
  let { value, label, mono = true } = $props();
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
    <input {id} readonly {value} class:mono onfocus={(e) => e.target.select()}>
    <button type="button" class="button" class:primary={!copied} onclick={copy}>{copied ? 'Copied' : 'Copy'}</button>
  </div>
</div>

<style>
  .row { display: flex; gap: 8px; }
  .row input { flex-grow: 1; min-width: 0; }
  .mono { font-family: var(--mono); font-size: 13.5px; }
  .row .button { width: 96px; }
</style>
