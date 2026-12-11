<!-- A computer's page while it restarts, as the app's RestartBanner
     (restart_wait.dart): the steps as they go and how long it's been; once
     it's back, Connect; late, what may be the matter. The server words
     where it has got to (restart.rs); restart.js the steps. -->
<script>
  import Icon from './Icon.svelte';
  import { restartSteps, restartClock } from './restart.js';
  import { t } from './i18n.js';

  // restart: {phase, elapsed, safe} from the computer's listing.
  let { host, restart, onConnect = null } = $props();

  const steps = $derived(restartSteps(restart?.phase));
  const words = [t('restartStepDown'), t('restartStepUp')];
</script>

<div class="banner" aria-live="polite">
  {#if restart.phase === 'back'}
    <div class="line">
      <span class="ok"><Icon name="check-circle" size={22} /></span>
      <span class="grow">{t('restartBack', { host })}</span>
      {#if onConnect}<button class="button primary" type="button" onclick={onConnect}>{t('commonConnect')}</button>{/if}
    </div>
  {:else if restart.phase === 'late'}
    <div class="line top">
      <span class="faint"><Icon name="warning-circle" size={22} /></span>
      <span class="grow">{t('restartLate', { host })}</span>
    </div>
  {:else}
    <div class="line">
      <span class="spinner small" aria-hidden="true"></span>
      <b class="grow">{restart.safe ? t('restartSafeTitle', { host }) : t('restartTitle', { host })}</b>
      <span class="muted clock">{restartClock(restart.elapsed ?? 0)}</span>
    </div>
    <!-- Connecting is the session's step, not the page's. -->
    <div class="steps">
      {#each words as w, i (w)}
        <span class="step {steps[i]}"><i></i>{w}</span>
      {/each}
    </div>
  {/if}
</div>

<style>
  .banner { padding: var(--s4); border: 1px solid var(--border); border-radius: var(--r-md); background: var(--high); margin-bottom: var(--s4); }
  .line { display: flex; align-items: center; gap: var(--s3); }
  .line.top { align-items: flex-start; }
  .grow { flex: 1 1 auto; min-width: 0; }
  .ok { color: var(--online); display: inline-flex; }
  .faint { color: var(--text-2); display: inline-flex; }
  .clock { font-size: var(--fs-meta); font-variant-numeric: tabular-nums; }
  .steps { display: flex; flex-wrap: wrap; gap: var(--s2) var(--s4); margin-top: var(--s3); }
  .step { display: inline-flex; align-items: center; gap: 10px; color: var(--text-3); }
  .step.done { color: var(--text-2); }
  .step.now { color: var(--text); }
  .step i { width: 16px; height: 16px; border-radius: 50%; border: 2px solid var(--border-strong); flex: none; box-sizing: border-box; }
  .step.done i { background: var(--online); border-color: var(--online); }
  .step.now i { border-color: var(--accent); border-top-color: transparent; animation: spin 0.8s linear infinite; }
  @keyframes spin { to { transform: rotate(360deg); } }
  @media (prefers-reduced-motion: reduce) { .step.now i { animation: none; } }
</style>
