<!-- A button that opens a short menu of actions, as the app's popup menus
     ("…" on a host or a group heading). Closes on a choice, Escape, or a
     click anywhere else. items: [{ label, icon?, run, danger?, checked? }],
     '-' between groups, { heading } over one; an item with checked (true or false) is a choice,
     ticked when it's the one on, and with multi too one of several that can
     be on at once (the menu stays open to pick more). -->
<script>
  import Icon from './Icon.svelte';

  let { label, icon = 'dots-three-vertical', text = '', items, on = false, align = 'end' } = $props();
  let open = $state(false);
  let wrap;

  $effect(() => {
    if (!open) return;
    const away = (e) => { if (!wrap?.contains(e.target)) open = false; };
    const key = (e) => {
      // Escape closes the menu only, not a dialog it sits in.
      if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); open = false; wrap?.querySelector('button')?.focus(); }
    };
    document.addEventListener('pointerdown', away);
    document.addEventListener('keydown', key, true);
    queueMicrotask(() => wrap?.querySelector('[role^="menuitem"]')?.focus());
    return () => { document.removeEventListener('pointerdown', away); document.removeEventListener('keydown', key, true); };
  });

  // Up and down move between the choices, as a menu's do.
  function arrows(e) {
    if (e.key !== 'ArrowDown' && e.key !== 'ArrowUp') return;
    e.preventDefault();
    const all = [...wrap.querySelectorAll('[role^="menuitem"]')];
    const at = all.indexOf(document.activeElement);
    all[(at + (e.key === 'ArrowDown' ? 1 : all.length - 1)) % all.length]?.focus();
  }
</script>

<span class="wrap" bind:this={wrap}>
  <button class={text ? 'button' : 'icon'} class:small={!!text} class:on type="button" aria-haspopup="menu" aria-expanded={open}
    aria-label={text ? undefined : label} title={label} onclick={() => (open = !open)}>
    <Icon name={icon} size={18} />{text}
  </button>
  {#if open}
    <!-- svelte-ignore a11y_interactive_supports_focus -->
    <div class="menu" class:start={align === 'start'} role="menu" aria-label={label} onkeydown={arrows}>
      {#each items as it, i (it === '-' ? `-${i}` : it.heading ? `h-${i}` : it.label)}
        {#if it === '-'}
          <hr>
        {:else if it.heading}
          <span class="heading" role="presentation">{it.heading}</span>
        {:else if it.checked !== undefined}
          <button type="button" role={it.multi ? 'menuitemcheckbox' : 'menuitemradio'} aria-checked={it.checked}
            onclick={() => { if (!it.multi) open = false; it.run(); }}>
            <span class="tick">{#if it.checked}<Icon name="check" size={16} />{/if}</span>{#if it.icon}<Icon name={it.icon} size={18} />{/if}{it.label}
          </button>
        {:else}
          <button type="button" role="menuitem" class:danger={it.danger} onclick={() => { open = false; it.run(); }}>
            {#if it.icon}<Icon name={it.icon} size={18} />{/if}{it.label}
          </button>
        {/if}
      {/each}
    </div>
  {/if}
</span>

<style>
  .wrap { position: relative; display: inline-flex; }
  .menu.start { right: auto; left: 0; }
  .menu hr { border: 0; border-top: 1px solid var(--border); margin: 6px var(--s1); }
  .heading { padding: 6px 10px 2px; font-size: var(--fs-caption); font-weight: 600; text-transform: uppercase; letter-spacing: 0.04em; color: var(--text-3); }
  .tick { display: inline-flex; width: 16px; color: var(--accent); }
  /* A filter that's narrowing the list: tinted, as the chips are. */
  .icon.on, .button.on { background: var(--accent-muted); border-color: color-mix(in srgb, var(--accent) 40%, transparent); color: var(--accent); }
  .icon { display: inline-flex; align-items: center; justify-content: center; padding: var(--s2); border: 0; border-radius: var(--r-sm);
    background: transparent; color: var(--text-3); cursor: pointer; }
  .icon:hover, .icon[aria-expanded='true'] { background: var(--high); color: var(--text); }
  .icon:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .menu { position: absolute; top: calc(100% + 4px); right: 0; z-index: 6; display: flex; flex-direction: column; min-width: 200px; padding: 6px;
    border: 1px solid var(--border-strong); border-radius: var(--r-md); background: var(--raised); box-shadow: var(--shadow-md); }
  /* Its words at the start, never centered (a touch screen's rule for an
     icon button would center a choice with an icon). */
  .menu button { display: flex; align-items: center; justify-content: flex-start; gap: 10px; padding: 9px 10px; border: 0; border-radius: var(--r-sm); background: none; color: var(--text);
    font: inherit; font-size: var(--fs-body); text-align: left; cursor: pointer; white-space: nowrap; }
  .menu button:hover, .menu button:focus-visible { background: var(--high); outline: 0; }
  .menu button :global(svg) { color: var(--text-3); flex: none; }
  .menu button.danger, .menu button.danger :global(svg) { color: var(--danger); }
  .menu .tick :global(svg) { color: var(--accent); }
</style>
