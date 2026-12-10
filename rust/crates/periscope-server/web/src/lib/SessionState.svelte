<!-- Where a session is when there's nothing to look at, as the app's
     SessionStateOverlay and the browser viewer have it: connecting (the last
     picture as a lens, or Periscope's mark; one line saying how far it's
     got; Cancel), or couldn't connect / disconnected (what happened, in
     words, with Details behind it; then leaving on the left, Try Again or
     Reconnect, and Wake and Connect last when it can be woken; on a phone,
     stacked with that on top). The key row, the toolbar and the stats are
     never shown over it. -->
<script>
  import { onDestroy } from 'svelte';
  import { t } from './i18n.js';
  import Icon from './Icon.svelte';
  import ConnectingMark from './ConnectingMark.svelte';
  import OsBadge from './OsBadge.svelte';
  import { fadeIn, fadeOut } from './motion.js';

  // kind: 'connecting', 'failed' (never got in) or 'ended' (was in).
  // status: the connecting line. detail: what happened. technical: the
  // protocol's own words, behind Details. picture: the last picture's URL.
  // os: { id, kernel, name } for its badge. backLabel: the way out (Back to
  // Computers). editLabel: a quieter second way (Change Sign-In).
  let { kind, name, endpoint = '', status = '', detail = '', technical = '', picture = null, os = null,
    onCancel = null, onRetry = null, onWake = null, onBack = null, backLabel = t('commonClose'),
    onEdit = null, editLabel = '', inline = false } = $props();
  // inline: in its own place on a page (a terminal tab) rather than over
  // the whole window.

  let showTechnical = $state(false);
  // Still connecting after a while: why it might be slow.
  let slow = $state(false);
  let slowTimer = null;
  $effect(() => {
    clearTimeout(slowTimer);
    slow = false;
    if (kind === 'connecting' && status !== undefined) slowTimer = setTimeout(() => (slow = true), 8000);
  });
  onDestroy(() => clearTimeout(slowTimer));

  const again = $derived(kind === 'failed' ? t('commonTryAgain') : t('sessionReconnect'));
</script>

<!-- In and out as a whole (the picture arriving under it, or the session
     ending over it) on the same cross-fade, as the app's. -->
<div class="state" class:ended={kind !== 'connecting'} class:inline in:fadeIn|global out:fadeOut|global>
  {#if picture}<img class="backdrop" src={picture} alt="">{/if}
  <div class="scrim"></div>
  <!-- Connecting giving way to what happened cross-fades, as the app's
       AnimatedSwitcher (Tk.move: in on ease, out on exit). -->
  {#key kind === 'connecting'}
  <div class="body" role={kind === 'connecting' ? 'status' : 'alert'} in:fadeIn out:fadeOut>
    {#if kind === 'connecting'}
      {#if picture}
        <div class="lens">
          <img src={picture} alt="">
          <!-- As the app's: a faint track on the picture's own rounded edge,
               and a short arc of light running round it, in pixels (no
               viewBox), so the corners stay the picture's at any width. -->
          <svg class="sweep" aria-hidden="true">
            <rect class="track" width="100%" height="100%" rx="20" ry="20" />
            <rect class="arc" width="100%" height="100%" rx="20" ry="20" pathLength="100" />
          </svg>
          {#if os}<span class="badge"><OsBadge id={os.id} kernel={os.kernel} name={os.name} size={36} /></span>{/if}
        </div>
      {:else}
        <!-- No picture: the periscope, never the badge, as the app and the
             viewer show it. -->
        <ConnectingMark />
      {/if}
      <h2>{name}</h2>
      {#if endpoint}<span class="endpoint">{endpoint}</span>{/if}
      <p class="line"><span class="spinner small" aria-hidden="true"></span>{status || t('sessionStageConnecting')}</p>
      {#if slow}<p class="hint">{t('sessionSlowHint', { computer: name })}</p>{/if}
      {#if onCancel}<div class="actions"><button class="button text" type="button" onclick={onCancel}>{t('commonCancel')}</button></div>{/if}
    {:else}
      <span class="broken"><Icon name="link-break" size={30} /></span>
      <h2>{kind === 'failed' ? t('sessionCouldNotConnectTitle', { host: name }) : t('sessionEndedTitle', { host: name })}</h2>
      {#if detail}<p class="detail">{detail}</p>{/if}
      {#if technical}
        <button class="button text small" type="button" aria-expanded={showTechnical} onclick={() => (showTechnical = !showTechnical)}>
          {showTechnical ? t('sessionHideDetails') : t('sessionDetails')}</button>
        {#if showTechnical}<pre class="technical">{technical}</pre>{/if}
      {/if}
      <div class="actions">
        {#if onBack}<button class="button text" type="button" onclick={onBack}>{backLabel}</button>{/if}
        {#if onRetry}<button class="button" class:primary={!onWake} type="button" onclick={onRetry}><Icon name="arrow-counter-clockwise" size={18} />{again}</button>{/if}
        {#if onWake}<button class="button primary" type="button" onclick={onWake}><Icon name="lightning" size={18} />{t('hostsWakeAndConnect')}</button>{/if}
      </div>
      {#if onEdit}<button class="button text small" type="button" onclick={onEdit}><Icon name="pencil-simple" size={16} />{editLabel}</button>{/if}
    {/if}
  </div>
  {/key}
</div>

<style>
  .state { position: fixed; inset: 0; z-index: 30; display: grid; place-items: center; overflow: auto; background: var(--canvas); }
  .state.inline { position: relative; inset: auto; z-index: auto; min-height: min(70vh, 560px); background: transparent; border-radius: var(--r-lg); }
  .backdrop { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; filter: blur(36px); opacity: 0.55; transform: scale(1.1); }
  .ended .backdrop { opacity: 0.25; }
  .scrim { position: absolute; inset: 0; background: radial-gradient(ellipse at 50% 40%, color-mix(in srgb, var(--accent) 8%, transparent), color-mix(in srgb, var(--canvas) 85%, transparent)); }
  .ended .scrim { background: radial-gradient(ellipse at 50% 40%, color-mix(in srgb, var(--danger) 8%, transparent), color-mix(in srgb, var(--canvas) 85%, transparent)); }
  .body { grid-area: 1 / 1; position: relative; display: flex; flex-direction: column; align-items: center; gap: var(--s2); max-width: 560px; width: 100%;
    padding: var(--s5) var(--s4); text-align: center; }
  h2 { margin: var(--s4) 0 0; font-size: var(--fs-title); overflow-wrap: anywhere; }
  .endpoint { font-family: var(--mono); font-size: var(--fs-meta); color: var(--text-3); overflow-wrap: anywhere; }
  .line { display: flex; align-items: center; gap: var(--s2); margin: 10px 0 0; font-size: var(--fs-body); }
  .hint, .detail { margin: var(--s1) 0 0; font-size: var(--fs-body); color: var(--text-2); }
  .detail { font-size: var(--fs-body); user-select: text; }
  .technical { width: 100%; margin: 0; padding: var(--s3); border-radius: var(--r-md); border: 1px solid var(--border); background: var(--mono-bg, var(--surface));
    font-family: var(--mono); font-size: var(--fs-caption); color: var(--text-2); white-space: pre-wrap; overflow-wrap: anywhere; text-align: center; }
  .actions { display: flex; flex-wrap: wrap; justify-content: center; gap: var(--s2); margin-top: var(--s4); }
  .actions .button { justify-content: center; }
  .lens { position: relative; width: min(280px, 100%); aspect-ratio: 16 / 10; }
  .lens img { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; border-radius: var(--r-lg); display: block; }
  .sweep { position: absolute; inset: 0; width: 100%; height: 100%; overflow: visible; }
  .sweep rect { fill: none; stroke: var(--accent); }
  .sweep .track { stroke-width: 1.5; stroke-opacity: 0.25; }
  .sweep .arc { stroke-width: 2.5; stroke-linecap: round; stroke-dasharray: 18 82; animation: sweep 1.6s linear infinite; }
  @keyframes sweep { to { stroke-dashoffset: -100; } }
  .badge { position: absolute; right: -10px; bottom: -10px; }
  .broken { width: 64px; height: 64px; border-radius: 50%; display: grid; place-items: center; background: var(--danger-muted); color: var(--danger); }
  @media (prefers-reduced-motion: reduce) { .sweep .arc { animation: none; } }
  @media (max-width: 400px) {
    .ended .actions { flex-direction: column-reverse; align-items: stretch; width: 100%; }
  }
</style>
