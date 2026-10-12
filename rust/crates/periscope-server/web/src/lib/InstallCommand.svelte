<!-- An install command for a computer: its platform (Windows or Linux, the
     one this page is open on to start with), who it's for (Whole Computer,
     the service, or Just Me), what that means, and the command to copy.
     The app's Add a Computer, the install link's page and deploy keys show
     the same. -->
<script>
  import Copy from './Copy.svelte';
  import Segmented from './Segmented.svelte';
  import { t } from './i18n.js';
  import { detectPlatform, defaultFor, installCommand, installMeaning, installWhere } from './install.js';

  let { url, platform: start = detectPlatform(), label = t('installCommand') } = $props();

  let platform = $state(start);
  let who = $state(defaultFor(start));

  function pickPlatform(p) {
    platform = p;
    who = defaultFor(p);
  }
</script>

<div class="install">
  <div class="choices">
    <Segmented label={t('installPlatform')} value={platform} onchange={pickPlatform} options={[
      { value: 'windows', label: t('installWindows') },
      { value: 'linux', label: t('installLinux') },
    ]} />
    <Segmented label={t('installFor')} value={who} onchange={(v) => (who = v)} options={[
      { value: 'computer', label: t('installComputer') },
      { value: 'me', label: t('installMe') },
    ]} />
  </div>
  <p class="muted">{who === defaultFor(platform) ? `${t('installRecommended')} ` : ''}{installMeaning(platform, who)} {installWhere(platform)}</p>
  <Copy {label} value={installCommand(url, platform, who)} />
</div>

<style>
  .install { display: flex; flex-direction: column; gap: var(--s3); }
  .choices { display: flex; flex-wrap: wrap; gap: 10px; }
  p { margin: 0; font-size: var(--fs-body); }
</style>
