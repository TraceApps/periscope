<!-- One of a few choices, side by side, the chosen one under a pill that
     slides to whichever is picked. Arrow keys move between them, as a
     radio group's do.

     options: [{ value, label, disabled?, note? }] (note: a small tag under
     the label, as "Admins" on one only admins can pick). fill: the
     choices share the whole width equally. Where they don't fit on one line
     (a phone) they scroll sideways, the ends fading, rather than wrap, as
     the app's PillChoice. -->
<script>
  let { options, value, onchange, label, disabled = false, fill = false, small = false } = $props();

  let group;
  let pill = $state(null);
  // The first placing doesn't slide (from nowhere); after it, each does.
  let ready = $state(false);

  // More to scroll to on either side: that end fades.
  let fadeStart = $state(false);
  let fadeEnd = $state(false);
  function edges() {
    if (!group) return;
    fadeStart = group.scrollLeft > 1;
    fadeEnd = group.scrollLeft + group.clientWidth < group.scrollWidth - 1;
  }

  function place() {
    const on = group?.querySelector('[aria-checked="true"]');
    pill = on ? { x: on.offsetLeft, y: on.offsetTop, w: on.offsetWidth, h: on.offsetHeight } : null;
    edges();
  }

  $effect(() => {
    value;
    options;
    place();
    // The chosen one in view, where the row scrolls.
    const on = group?.querySelector('[aria-checked="true"]');
    if (on && group.scrollWidth > group.clientWidth) {
      const left = on.offsetLeft - 24;
      const right = on.offsetLeft + on.offsetWidth + 24 - group.clientWidth;
      if (group.scrollLeft > left) group.scrollLeft = Math.max(0, left);
      else if (group.scrollLeft < right) group.scrollLeft = right;
    }
    if (!ready) requestAnimationFrame(() => (ready = true));
  });

  // Text size, a narrower window, wrapping: placed again.
  $effect(() => {
    const seen = new ResizeObserver(place);
    seen.observe(group);
    return () => seen.disconnect();
  });

  function pick(option) {
    if (disabled || option.disabled || option.value === value) return;
    onchange(option.value);
  }

  function key(e) {
    const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
    if (!step) return;
    e.preventDefault();
    const open = options.filter((o) => !o.disabled);
    const at = open.findIndex((o) => o.value === value);
    const next = open[(at + step + open.length) % open.length];
    if (!next) return;
    pick(next);
    // Focus follows the choice, as in a radio group.
    requestAnimationFrame(() => group.querySelector('[aria-checked="true"]')?.focus());
  }
</script>

<div class="segmented" class:fill class:small class:ready role="radiogroup" tabindex="-1" aria-label={label} aria-disabled={disabled || undefined}
  class:fade-start={fadeStart} class:fade-end={fadeEnd} bind:this={group} onkeydown={key} onscroll={edges} style:--count={options.length}>
  {#if pill}
    <span class="pill" aria-hidden="true"
      style:transform="translate({pill.x}px, {pill.y}px)" style:width="{pill.w}px" style:height="{pill.h}px"></span>
  {/if}
  {#each options as option (option.value)}
    {@const on = option.value === value}
    <button type="button" role="radio" aria-checked={on} class:on class:noted={option.note}
      tabindex={on ? 0 : -1} disabled={disabled || option.disabled} onclick={() => pick(option)}>
      <span>{option.label}</span>
      {#if option.note}<span class="note">{option.note}</span>{/if}
    </button>
  {/each}
</div>

<style>
  .segmented { position: relative; display: inline-flex; flex-wrap: nowrap; gap: var(--s1); padding: var(--s1); border-radius: var(--r-md);
    background: var(--surface); border: 1px solid var(--border); max-width: 100%; overflow-x: auto; scrollbar-width: none; }
  .segmented::-webkit-scrollbar { display: none; }
  .segmented.fade-start { mask-image: linear-gradient(to right, transparent, #000 28px); }
  .segmented.fade-end { mask-image: linear-gradient(to left, transparent, #000 28px); }
  .segmented.fade-start.fade-end { mask-image: linear-gradient(to right, transparent, #000 28px, #000 calc(100% - 28px), transparent); }
  .segmented.fill { display: grid; grid-template-columns: repeat(var(--count), 1fr); width: 100%; }
  .pill { position: absolute; top: 0; left: 0; border-radius: var(--r-sm); background: var(--accent-muted);
    box-shadow: inset 0 0 0 1px color-mix(in srgb, var(--accent) 35%, transparent); pointer-events: none; }
  .ready .pill { transition: transform var(--move) cubic-bezier(0.2, 0, 0, 1), width var(--move) cubic-bezier(0.2, 0, 0, 1),
    height var(--move) cubic-bezier(0.2, 0, 0, 1); }
  button { position: relative; display: inline-flex; flex-direction: column; align-items: center; justify-content: center;
    flex: none; white-space: nowrap; min-height: 36px; padding: 0 14px; border: 0; border-radius: var(--r-sm); background: transparent; color: var(--text-2);
    font-size: var(--fs-body); font-weight: 500; line-height: 1.2; text-align: center; cursor: pointer; transition: color var(--quick); }
  .fill button { min-height: 40px; padding: 0 var(--s2); white-space: normal; flex: initial; }
  .small button { min-height: 32px; padding: 0 var(--s3); font-size: var(--fs-meta); }
  /* A finger's height on a touch screen, whatever the size. */
  @media (pointer: coarse) { button, .fill button, .small button { min-height: var(--min-tap); } }
  button:hover:not(:disabled):not(.on) { color: var(--text); }
  button.on { color: var(--accent); font-weight: 600; }
  button:disabled { cursor: default; }
  button:disabled:not(.on) { color: var(--text-3); }
  .segmented[aria-disabled] { opacity: 0.6; }
  button:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .note { margin-top: 2px; font-size: var(--fs-caption); line-height: 1.5; font-weight: 600; padding: 1px 6px; border-radius: var(--r-sm);
    background: var(--border); color: var(--text-2); }
  @media (prefers-reduced-motion: reduce) {
    .ready .pill { transition: none; }
  }
</style>
