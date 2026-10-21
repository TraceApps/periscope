<!-- Sleep, Restart and Shut Down as tiles, as the app's Power panel
     (power_sheet.dart): for PowerDialog and the terminal's Power. -->
<script>
  import Icon from './Icon.svelte';
  import { t } from './i18n.js';

  // mac: the machine can be woken again (Sleep says so).
  let { actions, mac = false, onPick } = $props();

  const TILES = {
    sleep: { title: t('powerSleep'), icon: 'moon', tint: 'sleep' },
    restart: { title: t('powerRestart'), icon: 'repeat', tint: 'accent' },
    shutdown: { title: t('powerShutDown'), icon: 'power', tint: 'danger' },
  };
  const body = (a) => ({
    sleep: mac ? t('powerSleepBody') : t('powerSleepNoWakeBody'),
    restart: t('powerRestartBody'),
    shutdown: t('powerShutDownBody'),
  })[a];
</script>

<div class="tiles" class:across={actions.length > 1}>
  {#each actions as a (a)}
    <button class="tile" type="button" onclick={() => onPick(a)}>
      <span class="dot {TILES[a].tint}"><Icon name={TILES[a].icon} size={21} /></span>
      <span class="words"><b>{TILES[a].title}</b><span class="muted">{body(a)}</span></span>
    </button>
  {/each}
</div>

<style>
  .tiles { display: flex; flex-direction: column; gap: var(--s3); }
  /* Side by side where there is room, as the app's. */
  @media (min-width: 600px) {
    .tiles.across { flex-direction: row; }
    .tiles.across .tile { flex: 1 1 0; flex-direction: column; }
  }
  .tile { display: flex; gap: var(--s3); align-items: flex-start; padding: var(--s4); border: 1px solid var(--border); border-radius: var(--r-md);
    background: var(--high); color: var(--text); font: inherit; text-align: left; cursor: pointer; }
  .tile:hover { border-color: var(--border-hover); }
  .tile:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .dot { flex: none; display: inline-flex; align-items: center; justify-content: center; width: 40px; height: 40px; border-radius: 50%; }
  .dot.sleep { color: var(--asleep); background: color-mix(in srgb, var(--asleep) 14%, transparent); }
  .dot.accent { color: var(--accent); background: color-mix(in srgb, var(--accent) 14%, transparent); }
  .dot.danger { color: var(--danger); background: color-mix(in srgb, var(--danger) 14%, transparent); }
  .words { display: flex; flex-direction: column; gap: 2px; }
  .words b { font-size: var(--fs-body); font-weight: 600; }
  .words .muted { font-size: var(--fs-meta); }
</style>
