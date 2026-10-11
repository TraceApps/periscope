<!-- A button that opens a short menu of actions, as the app's popup menus
     ("…" on a host or a group heading). Closes on a choice, Escape, or a
     click anywhere else. items: [{ label, icon?, run, danger?, checked? }],
     '-' between groups; an item with checked (true or false) is a choice,
     ticked when it's the one on, and with multi too one of several that can
     be on at once (the menu stays open to pick more). -->
<script>
  import Icon from './Icon.svelte';

  let { label, icon = 'dots-three-vertical', text = '', items, small = true, on = false, align = 'end' } = $props();
  let open = $state(false);
  let wrap;

  $effect(() => {
    if (!open) return;
    const away = (e) => { if (!wrap?.contains(e.target)) open = false; };
    const key = (e) => {
      if (e.key === 'Escape') { open = false; wrap?.querySelector('button')?.focus(); }
    };
    document.addEventListener('pointerdown', away);
    document.addEventListener('keydown', key);
    queueMicrotask(() => wrap?.querySelector('[role^="menuitem"]')?.focus());
    return () => { document.removeEventListener('pointerdown', away); document.removeEventListener('keydown', key); };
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
  <button class={text ? 'button' : 'icon'} class:small={small && !!text} class:on type="button" aria-haspopup="menu" aria-expanded={open}
    aria-label={text ? undefined : label} title={label} onclick={() => (open = !open)}>
    <Icon name={icon} size={18} />{text}
  </button>
  {#if open}
    <!-- svelte-ignore a11y_interactive_supports_focus -->
    <div class="menu" class:start={align === 'start'} role="menu" aria-label={label} onkeydown={arrows}>
      {#each items as it, i (it === '-' ? `-${i}` : it.label)}
        {#if it === '-'}
          <hr>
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
  .menu hr { border: 0; border-top: 1px solid var(--border); margin: 6px 4px; }
  .tick { display: inline-flex; width: 16px; color: var(--accent); }
  /* A filter that's narrowing the list: tinted, as the chips are. */
  .icon.on, .button.on { background: var(--accent-muted); border-color: color-mix(in srgb, var(--accent) 40%, transparent); color: var(--accent); }
  .icon { display: inline-flex; align-items: center; justify-content: center; padding: 8px; border: 0; border-radius: var(--r-sm);
    background: transparent; color: var(--text-3); cursor: pointer; }
  .icon:hover, .icon[aria-expanded='true'] { background: var(--high); color: var(--text); }
  .icon:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .button.small { height: 34px; padding: 0 14px; font-size: 14px; white-space: nowrap; }
  .menu { position: absolute; top: calc(100% + 4px); right: 0; z-index: 6; display: flex; flex-direction: column; min-width: 200px; padding: 6px;
    border: 1px solid var(--border-strong); border-radius: var(--r-md); background: var(--raised); box-shadow: 0 8px 24px rgb(0 0 0 / 0.25); }
  .menu button { display: flex; align-items: center; gap: 10px; padding: 9px 10px; border: 0; border-radius: var(--r-sm); background: none; color: var(--text);
    font: inherit; font-size: 14px; text-align: left; cursor: pointer; white-space: nowrap; }
  .menu button:hover, .menu button:focus-visible { background: var(--high); outline: 0; }
  .menu button :global(svg) { color: var(--text-3); flex: none; }
  .menu button.danger, .menu button.danger :global(svg) { color: var(--danger); }
  .menu .tick :global(svg) { color: var(--accent); }
</style>
