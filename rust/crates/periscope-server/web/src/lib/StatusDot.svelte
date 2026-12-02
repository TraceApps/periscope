<!-- Whether a computer can be reached, as the app's StatusDot: status by
     light and shape, so it reads in grayscale and without telling the
     colors apart. online: filled disc (in-use: a ring around it); asleep:
     crescent; offline: hollow ring; unknown: dotted ring (checking, or
     untold: checked, but a minute's recheck can't tell). Its
     word is said to a screen reader unless [announce] is off because the
     word is written beside it. -->
<script>
  import { t } from './i18n.js';
  let { status = 'unknown', size = 9, announce = true, pulse = false } = $props();
  const words = { online: t('statusOnline'), 'in-use': t('statusInUse'), asleep: t('statusAsleep'), offline: t('statusOffline'), unknown: t('statusChecking'), untold: t('statusUnknown') };
  const colors = { online: 'var(--online)', 'in-use': 'var(--online)', asleep: 'var(--asleep)', offline: 'var(--offline)', unknown: 'var(--text-3)' };
  const color = $derived(colors[status] ?? colors.unknown);
</script>

<svg class="dot" class:pulse width={size} height={size} viewBox="0 0 10 10" style:color
  role={announce ? 'img' : undefined} aria-label={announce ? words[status] ?? words.unknown : undefined} aria-hidden={announce ? undefined : 'true'}>
  {#if announce}<title>{words[status] ?? words.unknown}</title>{/if}
  {#if status === 'online'}
    <circle cx="5" cy="5" r="5" fill="currentColor" />
  {:else if status === 'in-use'}
    <circle cx="5" cy="5" r="2.9" fill="currentColor" />
    <circle cx="5" cy="5" r="4.35" fill="none" stroke="currentColor" stroke-width="1.3" />
  {:else if status === 'asleep'}
    <path d="M6.6 1.1A4.6 4.6 0 1 0 9.1 7.3 3.6 3.6 0 0 1 6.6 1.1Z" fill="currentColor" />
  {:else if status === 'offline'}
    <circle cx="5" cy="5" r="3.45" fill="none" stroke="currentColor" stroke-width="1.7" />
  {:else}
    <circle cx="5" cy="5" r="3.5" fill="none" stroke="currentColor" stroke-width="1.5" stroke-dasharray="1.4 1.35" stroke-linecap="round" />
  {/if}
</svg>

<style>
  .dot { flex: none; display: inline-block; }
  .pulse { animation: pulse 1.2s ease-in-out infinite; }
  @keyframes pulse { 50% { opacity: 0.35; } }
  @media (prefers-reduced-motion: reduce) { .pulse { animation: none; } }
</style>
