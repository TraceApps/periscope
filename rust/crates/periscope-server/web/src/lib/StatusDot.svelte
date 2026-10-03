<!-- Whether a computer can be reached, as the app's StatusDot: a shape as
     well as a color, so it reads without telling green from amber.
     online (and in use): filled disc; asleep: ring; offline: dash;
     unknown: faint dot. Its word is said to a screen reader unless
     [announce] is off because the word is written beside it. -->
<script>
  let { status = 'unknown', size = 9, announce = true, pulse = false } = $props();
  const words = { online: 'Online', asleep: 'Asleep', offline: 'Offline', unknown: 'Checking' };
  const colors = { online: 'var(--online)', asleep: 'var(--asleep)', offline: 'var(--offline)', unknown: 'var(--text-3)' };
  const color = $derived(colors[status] ?? colors.unknown);
</script>

<svg class="dot" class:pulse width={size} height={size} viewBox="0 0 10 10" style:color
  role={announce ? 'img' : undefined} aria-label={announce ? words[status] : undefined} aria-hidden={announce ? undefined : 'true'}>
  {#if announce}<title>{words[status]}</title>{/if}
  {#if status === 'online'}
    <circle cx="5" cy="5" r="5" fill="currentColor" />
  {:else if status === 'asleep'}
    <circle cx="5" cy="5" r="3.6" fill="none" stroke="currentColor" stroke-width="2.8" />
  {:else if status === 'offline'}
    <path d="M1.5 5h7" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" />
  {:else}
    <circle cx="5" cy="5" r="2.75" fill="currentColor" opacity="0.55" />
  {/if}
</svg>

<style>
  .dot { flex: none; display: inline-block; }
  .pulse { animation: pulse 1.2s ease-in-out infinite; }
  @keyframes pulse { 50% { opacity: 0.35; } }
  @media (prefers-reduced-motion: reduce) { .pulse { animation: none; } }
</style>
