<!-- Copy, as a quiet text button (one primary button per view), as the
     app's CopyButton: copies [value], and shows a check and "Copied" for a
     moment. [icon]: only the icon, with [label] as its name (a phone). -->
<script>
  import Icon from './Icon.svelte';
  import { t } from './i18n.js';
  let { value, label = t('manageCopy'), icon = false } = $props();
  let copied = $state(false);

  async function copy() {
    try {
      await navigator.clipboard.writeText(value);
    } catch {
      const area = document.createElement('textarea');
      area.value = value;
      document.body.append(area);
      area.select();
      document.execCommand('copy');
      area.remove();
    }
    copied = true;
    setTimeout(() => (copied = false), 1600);
  }
</script>

{#if icon}
  <button type="button" class="icon-button" aria-label={label} title={copied ? t('wakeDetailsCopied') : label} onclick={copy}>
    <Icon name={copied ? 'check-circle' : 'copy'} size={20} />
  </button>
{:else}
  <button type="button" class="button text" onclick={copy}>
    <Icon name={copied ? 'check-circle' : 'copy'} size={18} />{copied ? t('wakeDetailsCopied') : label}
  </button>
{/if}
