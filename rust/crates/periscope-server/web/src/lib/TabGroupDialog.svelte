<!-- A tab group's name and color, for a new one or one being edited, as the
     app's (lib/features/sessions/tab_group_dialog.dart). -->
<script>
  import { untrack } from 'svelte';
  import Modal from './Modal.svelte';
  import Icon from './Icon.svelte';
  import { t } from './i18n.js';
  import { ACCENTS } from './accents.g.js';
  import { TAB_GROUP_COLORS } from './tab-order.js';

  let { title, name: was, color: had, onSave, onClose } = $props();
  let name = $state(untrack(() => was));
  let color = $state(untrack(() => had));
  const hex = (c) => ACCENTS.find(([, n]) => n === c)[0];
  const NAMES = {
    Blue: t('settingsAccentBlue'), Mint: t('settingsAccentMint'), Purple: t('settingsAccentPurple'), Orange: t('settingsAccentOrange'),
    Pink: t('settingsAccentPink'), Yellow: t('settingsAccentYellow'), Red: t('settingsAccentRed'), Graphite: t('settingsAccentGraphite'),
  };
  const all = (node) => node.select();
</script>

<Modal {title} {onClose}>
  {#snippet children(close)}
    <form class="form" onsubmit={(e) => { e.preventDefault(); if (!name.trim()) return; onSave({ name: name.trim(), color }); close(); }}>
      <div class="field"><label for="tg-name">{t('hostsGroupName')}</label>
        <input id="tg-name" bind:value={name} maxlength="40" required autocomplete="off" use:all>
      </div>
      <fieldset>
        <legend>{t('tabsGroupColor')}</legend>
        {#each TAB_GROUP_COLORS as c (c)}
          <label class="pick" title={NAMES[c]}>
            <input type="radio" name="tg-color" value={c} bind:group={color} aria-label={NAMES[c]}>
            <i style:background={hex(c)}>{#if color === c}<Icon name="check" size={18} />{/if}</i>
          </label>
        {/each}
      </fieldset>
      <div class="end">
        <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
        <button class="button primary" disabled={!name.trim()}>{t('editorSave')}</button>
      </div>
    </form>
  {/snippet}
</Modal>

<style>
  .form { display: flex; flex-direction: column; gap: var(--s4); }
  .end { display: flex; justify-content: flex-end; gap: var(--s2); }
  fieldset { display: flex; flex-wrap: wrap; margin: 0; padding: 0; border: 0; min-width: 0; }
  legend { padding: 0; margin-bottom: var(--s1); font-size: var(--fs-meta); font-weight: 600; }
  .pick { position: relative; display: inline-flex; width: 44px; height: 44px; align-items: center; justify-content: center; cursor: pointer; }
  .pick input { position: absolute; inset: 0; width: 100%; height: 100%; margin: 0; opacity: 0; cursor: pointer; }
  .pick i { display: inline-flex; width: 30px; height: 30px; align-items: center; justify-content: center; border-radius: 50%; color: #1c1505; }
  .pick input:focus-visible + i { outline: 2px solid var(--accent); outline-offset: 2px; }
</style>
