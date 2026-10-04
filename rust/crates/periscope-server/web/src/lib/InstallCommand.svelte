<!-- An install command for a computer: its platform (Windows or Linux, the
     one this page is open on to start with), who it's for (Whole Computer,
     the service, or Just Me), what that means, and the command to copy.
     The app's Add a Computer, the install link's page and deploy keys show
     the same. -->
<script>
  import Copy from './Copy.svelte';
  import Segmented from './Segmented.svelte';
  import { detectPlatform, defaultFor, installCommand, installMeaning, installWhere } from './install.js';

  let { url, platform: start = detectPlatform(), label = 'Install Command' } = $props();

  let platform = $state(start);
  let who = $state(defaultFor(start));

  function pickPlatform(p) {
    platform = p;
    who = defaultFor(p);
  }
</script>

<div class="install">
  <div class="choices">
    <Segmented label="Platform" value={platform} onchange={pickPlatform} options={[
      { value: 'windows', label: 'Windows' },
      { value: 'linux', label: 'Linux' },
    ]} />
    <Segmented label="Install For" value={who} onchange={(v) => (who = v)} options={[
      { value: 'computer', label: 'Whole Computer' },
      { value: 'me', label: 'Just Me' },
    ]} />
  </div>
  <p class="muted">{who === defaultFor(platform) ? 'Recommended. ' : ''}{installMeaning(platform, who)} {installWhere(platform)}</p>
  <Copy {label} value={installCommand(url, platform, who)} />
</div>

<style>
  .install { display: flex; flex-direction: column; gap: 12px; }
  .choices { display: flex; flex-wrap: wrap; gap: 10px; }
  p { margin: 0; font-size: 14px; }
</style>
