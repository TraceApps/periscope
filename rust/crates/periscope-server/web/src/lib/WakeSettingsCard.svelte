<!-- Settings > Wake: how waking behaves in this browser, as the app's
     Settings > Wake (Waking). Your Wake Routers go with your account, so
     they're under Account > Your Data, on both sides; this links there, as
     the app's Settings > Wake does. -->
<script>
  import { t } from './i18n.js';
  import Icon from './Icon.svelte';
  import { appearance, save as saveLook, chose } from './appearance.svelte.js';
  import { goTo } from './wake-routers.js';

  function routers(e) {
    e.preventDefault();
    goTo('/account');
    // Once Account is in the page: its Wake Routers in view.
    requestAnimationFrame(() => requestAnimationFrame(() => document.getElementById('wake-routers')?.scrollIntoView({ block: 'start' })));
  }
</script>

<section class="card panel" aria-labelledby="wake-settings">
  <h2 id="wake-settings">{t('hostsPointWakeTitle')}</h2>
  <label class="setting">
    <span class="what"><span class="label">{t('settingsConfirmWake')}</span>
      <span class="hint">{t('settingsConfirmWakeBody')}</span></span>
    <input type="checkbox" role="switch" class="switch" checked={appearance.confirmWake}
      onchange={(e) => { appearance.confirmWake = e.currentTarget.checked; saveLook(); chose('confirm_wake'); }}>
  </label>
  <a class="link-row" href="/account#wake-routers" onclick={routers}>
    <span class="tile" aria-hidden="true"><Icon name="wifi-high" size={20} /></span>
    <span class="what"><span class="label">{t('settingsWakeRouters')}</span>
      <span class="hint">{t('settingsWakeRoutersInAccount')}</span></span>
    <span class="go" aria-hidden="true"><Icon name="caret-right" size={18} /></span>
  </a>
</section>

<style>
  .setting { display: flex; align-items: center; justify-content: space-between; gap: var(--s4); }
  .what { display: flex; flex-direction: column; gap: 2px; flex: 1 1 0; min-width: 0; }
  .label { font-weight: 600; }
  .hint { font-size: var(--fs-meta); color: var(--text-3); }
  .switch { appearance: none; position: relative; width: 44px; height: 26px; flex: none; margin: 0; border-radius: var(--r-md);
    background: var(--border-strong); cursor: pointer; transition: background var(--quick); }
  .switch::before { content: ''; position: absolute; top: 3px; left: 3px; width: 20px; height: 20px; border-radius: 50%;
    background: #fff; transition: transform var(--quick); }
  .switch:checked { background: var(--accent-fill); }
  .switch:checked::before { transform: translateX(18px); background: var(--on-accent); }
  .switch:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .link-row { display: flex; align-items: center; gap: var(--s3); margin: 0 calc(-1 * var(--s3)); padding: var(--s3);
    border-radius: var(--r-md); color: var(--text); text-decoration: none; }
  .link-row:hover { background: var(--high); }
  .link-row:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .tile { display: inline-flex; align-items: center; justify-content: center; width: 36px; height: 36px; flex: none;
    border-radius: var(--r-md); background: var(--high); color: var(--text-2); }
  .go { display: inline-flex; color: var(--text-3); }
</style>
