<!-- A choice of one from a list, drawn as the console draws its menus
     (MenuButton) rather than the browser's own box, as the app's dropdowns
     open a raised, rounded menu: the current one ticked, up and down to
     move, Enter to pick, Escape to close, a letter to jump. It shows the
     [value] it's given and says a choice with onchange(value); it doesn't
     keep one of its own, so a save that fails shows the old one again.
     options: [{ value, label }]. variant 'field' is a form field's box,
     'inline' the value and a caret, for a setting's row. -->
<script>
  import Icon from './Icon.svelte';

  let { value, options, onchange, label = '', id = undefined, disabled = false, variant = 'field' } = $props();

  let open = $state(false);
  let trigger = $state();
  let list = $state();
  let at = $state({ left: 0, top: 0, width: 0, up: false, max: 320 });
  const listId = `sel-${Math.random().toString(36).slice(2)}`;

  const chosen = $derived(options.find((o) => o.value === value) ?? null);

  function place() {
    const r = trigger.getBoundingClientRect();
    const zoom = parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--zoom')) || 1;
    const below = innerHeight / zoom - r.bottom / zoom - 12;
    const above = r.top / zoom - 12;
    const up = below < 200 && above > below;
    at = { left: r.left / zoom, top: up ? r.top / zoom : r.bottom / zoom, width: r.width / zoom, up, max: Math.min(320, up ? above : below) };
  }

  function show() {
    if (disabled) return;
    place();
    open = true;
    queueMicrotask(() => (list?.querySelector('[aria-selected="true"]') ?? list?.querySelector('[role="option"]'))?.focus());
  }

  function close(refocus = true) {
    open = false;
    if (refocus) trigger?.focus();
  }

  function pick(o) {
    close();
    if (o.value !== value) onchange?.(o.value);
  }

  $effect(() => {
    if (!open) return;
    const away = (e) => { if (!list?.contains(e.target) && !trigger?.contains(e.target)) close(false); };
    const moved = (e) => { if (!list?.contains(e.target)) close(false); };
    document.addEventListener('pointerdown', away, true);
    addEventListener('resize', place);
    addEventListener('scroll', moved, true);
    return () => {
      document.removeEventListener('pointerdown', away, true);
      removeEventListener('resize', place);
      removeEventListener('scroll', moved, true);
    };
  });

  function onTriggerKey(e) {
    if (['ArrowDown', 'ArrowUp', 'Enter', ' '].includes(e.key)) {
      e.preventDefault();
      show();
    }
  }

  function onListKey(e) {
    const all = [...list.querySelectorAll('[role="option"]')];
    const i = all.indexOf(document.activeElement);
    const go = (n) => all[(n + all.length) % all.length]?.focus();
    if (e.key === 'ArrowDown') { e.preventDefault(); go(i + 1); }
    else if (e.key === 'ArrowUp') { e.preventDefault(); go(i - 1); }
    else if (e.key === 'Home') { e.preventDefault(); go(0); }
    else if (e.key === 'End') { e.preventDefault(); go(all.length - 1); }
    else if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); close(); }
    else if (e.key === 'Tab') close(false);
    else if (e.key.length === 1 && /\S/.test(e.key)) {
      // A letter: the next choice that starts with it.
      const k = e.key.toLowerCase();
      const from = all.slice(i + 1).concat(all.slice(0, i + 1));
      from.find((b) => b.textContent.trim().toLowerCase().startsWith(k))?.focus();
    }
  }
</script>

<button bind:this={trigger} {id} type="button" class="trigger" class:as-field={variant === 'field'} class:as-inline={variant === 'inline'} {disabled} aria-haspopup="listbox" aria-expanded={open}
  aria-controls={open ? listId : undefined} aria-label={label || undefined} onclick={() => (open ? close() : show())} onkeydown={onTriggerKey}>
  <span class="text">{chosen?.label ?? ''}</span>
  <Icon name="caret-up-down" size={16} />
</button>

{#if open}
  <!-- svelte-ignore a11y_interactive_supports_focus -->
  <div bind:this={list} id={listId} class="list" class:up={at.up} role="listbox" aria-label={label || chosen?.label} onkeydown={onListKey}
    style:left="{at.left}px" style:top="{at.top}px" style:min-width="{at.width}px" style:max-height="{at.max}px">
    {#each options as o (o.value)}
      <button type="button" role="option" aria-selected={o.value === value} onclick={() => pick(o)}>
        <span class="tick">{#if o.value === value}<Icon name="check" size={16} />{/if}</span>
        <span class="label">{o.label}</span>
      </button>
    {/each}
  </div>
{/if}

<style>
  .trigger { display: inline-flex; align-items: center; justify-content: space-between; gap: var(--s2); min-width: 0; max-width: 100%;
    font: inherit; font-size: var(--fs-body); color: var(--text); cursor: pointer; text-align: left; }
  .trigger .text { min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .trigger :global(svg) { flex: none; color: var(--text-3); }
  /* A form field: the same box as the console's text fields. */
  .trigger.as-field { width: 100%; height: 40px; padding: 0 10px 0 var(--s3); border: 1px solid var(--border-strong); border-radius: var(--r-md);
    background: var(--field); }
  .trigger.as-field:hover:not(:disabled) { border-color: var(--border-hover); }
  /* In a setting's row: the value in the accent and a caret, as the app shows it. */
  .trigger.as-inline { height: 36px; padding: 0 var(--s2) 0 10px; border: 1px solid transparent; border-radius: var(--r-sm); background: transparent;
    color: var(--accent); font-weight: 600; }
  @media (pointer: coarse) { .trigger.as-inline { height: var(--min-tap); } }
  .trigger.as-inline :global(svg) { color: var(--accent); }
  .trigger.as-inline:hover:not(:disabled) { background: var(--high); }
  .trigger[aria-expanded='true'].as-field { border-color: var(--accent); }
  .trigger:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .trigger:disabled { opacity: 0.55; cursor: default; }
  .list { position: fixed; z-index: 1000; display: flex; flex-direction: column; margin-top: var(--s1); padding: var(--s1); overflow-y: auto;
    border: 1px solid var(--border); border-radius: var(--r-md); background: var(--raised); box-shadow: var(--shadow-md);
    max-width: min(420px, calc(100vw - 32px)); box-sizing: border-box; }
  .list.up { transform: translateY(calc(-100% - 8px)); }
  .list button { display: flex; align-items: center; gap: var(--s2); min-height: 36px; padding: 6px 10px 6px 6px; border: 0; border-radius: var(--r-sm);
    background: transparent; color: var(--text); font: inherit; font-size: var(--fs-body); text-align: left; cursor: pointer; }
  .list button:hover, .list button:focus-visible { background: var(--high); outline: none; }
  .list button[aria-selected='true'] { color: var(--accent); font-weight: 600; }
  .tick { display: inline-flex; width: 16px; flex: none; }
  .label { min-width: 0; overflow-wrap: anywhere; }
</style>
