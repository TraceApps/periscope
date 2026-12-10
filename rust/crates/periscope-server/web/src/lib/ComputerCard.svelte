<!-- One machine in the Computers list, as the app's host card: a computer
     with the agent, a saved host or one shared with you, the same parts in
     the same places whichever it is. Grid is the lens (the last picture, lit
     when it's on, dimmed asleep, faded to its system's mark when off); List
     is the app's phone row; Compact is one line. The card itself connects
     (wakes first, asleep); everything else is in its menu. -->
<script>
  import { KIND_ICONS } from './kinds.js';
  import { t } from './i18n.js';
  import Icon from './Icon.svelte';
  import OsBadge from './OsBadge.svelte';
  import StatusDot from './StatusDot.svelte';
  import MenuButton from './MenuButton.svelte';
  import { untrack } from 'svelte';
  import { lensFrom } from './lens.svelte.js';
  import { promptParts } from './term-preview.js';
  import { loadPreview } from './term-preview-store.js';

  // item: { key, kind, name, favorite, status, waking, viewer, address,
  //   system, os, picture, owner, tags, lastSeen, page }
  // extra(item): what else it shows under its name (an agent's update).
  // view: grid, list or compact. picked/onPick: selection, where it can be.
  // drag: { start, end } for a saved host that can be dragged onto a group's
  // heading. item.synced: kept in step with the Periscope app (a mark by its kind).
  // onConnect: the card's action; onWake: asleep, Wake beside it.
  // onTag(t)/tagOn(t): a tag pill narrows the list to it.
  // slot: keep a checkbox's room though this one has none, so rows line up.
  // fresh: it joined while the list was open (it lights up once).
  let { item, view = 'grid', previews = true, menu = [], picked = false, selecting = false, slot = false, onPick = null, onConnect, onWake = null, onTag, tagOn, onPage = null, extra = null, fresh = false, drag = null } = $props();

  const KINDS = { agent: 'Agent', ssh: 'SSH', sftp: 'SFTP', rdp: 'RDP', vnc: 'VNC' };
  const asleep = $derived(item.status === 'asleep');
  // An SSH host's last terminal screen, where it has no picture (the app's).
  // Previews off (the View menu): the system's mark in place of either, as
  // the app's cards.
  const preview = $derived(previews && item.kind === 'ssh' && item.host ? loadPreview(item.host.id)?.split('\n') : null);
  const picture = $derived(previews ? item.picture : null);
  const off = $derived(item.status === 'offline');
  const dot = $derived(item.waking ? 'asleep' : item.viewer ? 'in-use' : item.status);
  const word = $derived(
    item.waking ? t('statusWaking')
      : item.viewer ? t('computerInUse', { who: item.viewer })
      : { online: t('statusOnline'), asleep: t('statusAsleep'), offline: t('statusOffline'), unknown: t('statusChecking'), untold: t('statusUnknown') }[item.status] ?? t('statusChecking'),
  );
  // What the card does when it's tapped, in words, for the hint and readers.
  // What tapping it does, in words, for the hint and screen readers: off
  // (or asleep with nobody here to wake it), a computer opens its page.
  const toPage = $derived(!!onPage && (off || (asleep && !onWake)));
  const action = $derived(toPage ? t('hostCardOpenPage') : asleep && onWake ? t('hostsWakeAndConnect') : t('commonConnect'));
  // The same, with its name, for screen readers.
  const actionFor = $derived(toPage ? t('commandPage', { name: item.name }) : asleep && onWake ? t('computersWakeAndConnectTo', { name: item.name }) : t('commandConnect', { name: item.name }));
  const can = $derived(!item.waking);
  const meta = $derived(item.address || item.system);

  // One sonar ping when it comes on from asleep (woken) or joins: the
  // signature's light, once, never on every poll.
  let ping = $state(false);
  $effect(() => { if (fresh) ping = true; });
  let was = untrack(() => (item.waking ? 'waking' : item.status));
  $effect(() => {
    const now = item.waking ? 'waking' : item.status;
    if (now === 'online' && (was === 'asleep' || was === 'waking')) ping = true;
    was = now;
  });
  $effect(() => {
    if (!ping) return;
    const done = setTimeout(() => (ping = false), 1400);
    return () => clearTimeout(done);
  });
</script>

{#snippet term(small)}
  <!-- Whole lines, newest last, the prompt in its colors and a cursor after
       the last: the app's _TerminalPreview. -->
  <span class="term" class:small aria-hidden="true">
    {#each preview as line, i (i)}
      {@const p = promptParts(line)}
      {@const last = i === preview.length - 1}
      <span class="line">{#if p}<span class="who">{p.who}</span><span class="where">{p.where}</span><span class="rest">{p.rest}</span>{:else}{line}{/if}{#if last}<span class="cur">▍</span>{/if}</span>
    {/each}
  </span>
{/snippet}

{#snippet mark(size)}
  {#if item.os?.id}<OsBadge id={item.os.id} kernel={item.os.kernel} {size} />
  {:else}<span class="glyph"><Icon name={KIND_ICONS[item.kind] ?? 'monitor'} size={Math.round(size * 0.6)} /></span>{/if}
{/snippet}

{#snippet status()}
  <span class="st" class:on={item.status === 'online'} class:sleep={asleep || item.waking} title={word}>
    <StatusDot status={dot} pulse={item.waking} announce={false} /><span class="word">{word}</span>
  </span>
{/snippet}

{#snippet tags()}
  {#if item.tags?.length}
    <span class="tags">{#each item.tags as tag (tag)}<button type="button" class="tag" class:on={tagOn(tag)} aria-pressed={tagOn(tag)}
      title={t('computersShowOnlyTag', { tag })} onclick={(e) => { e.stopPropagation(); onTag(tag); }}>{tag}</button>{/each}</span>
  {/if}
{/snippet}

{#snippet name()}
  <span class="nmrow">
    {#if onPage}
      <a class="name" href={item.page} onclick={(e) => { e.preventDefault(); onPage(); }}>{item.name}</a>
    {:else}
      <span class="name">{item.name}</span>
    {/if}
    {#if item.favorite}<span class="star" title={t('computersFavorite')}><Icon name="star-fill" size={14} /><span class="visually-hidden">{t('computersFavorite')}</span></span>{/if}
  </span>
{/snippet}

{#snippet syncMark(size)}
  {#if item.synced}<span class="synced" title={t('hostSyncedTip')}><Icon name="arrows-clockwise" {size} /><span class="visually-hidden">{t('hostSyncedTip')}.</span></span>{/if}
{/snippet}

{#snippet pick()}
  <!-- Rows: the box only while choosing, as the app's (Select in a card's
       menu starts it); a card's, also on hover. -->
  {#if onPick && (view === 'grid' || selecting || picked)}
    <!-- The label is the box's tap area on a touch screen (44 px). -->
    <label class="pickhit"><input class="pick" type="checkbox" aria-label={t('computersSelectOne', { name: item.name })} checked={picked} onchange={(e) => onPick(e.currentTarget.checked)}></label>
  {:else if slot && selecting && view !== 'grid'}
    <span class="pick" aria-hidden="true"></span>
  {/if}
{/snippet}

{#if view === 'grid'}
  <article class="card" class:picked class:selecting aria-label={item.name} draggable={drag ? 'true' : undefined}
    ondragstart={drag ? (e) => { e.dataTransfer.effectAllowed = 'move'; e.dataTransfer.setData('text/plain', item.name); drag.start(); } : undefined}
    ondragend={drag ? () => drag.end() : undefined}>
    <button type="button" class="lens" class:ping class:asleep class:off class:blank={(!picture && !preview) || off} aria-label="{actionFor}{item.synced ? `, ${t('hostSyncedTip').toLowerCase()}` : ''}" disabled={!can} onclick={(e) => { lensFrom(e.currentTarget); onConnect(); }}>
      {#if picture && !off}
        <img src={picture} alt="" loading="lazy" decoding="async">
      {:else if preview && !off}
        {@render term(false)}
      {:else}
        <span class="mark">{@render mark(48)}</span>
      {/if}
      <span class="kind">{@render syncMark(12)}{KINDS[item.kind] ?? item.kind}</span>
      {#if picture && !off}<span class="corner">{@render mark(22)}</span>{/if}
      {#if can}<span class="hint"><span>{action}</span></span>{/if}
    </button>
    {@render pick()}
    <div class="nm">{@render name()}<span class="end"><MenuButton label={t('computersMoreFor', { name: item.name })} items={menu} /></span></div>
    <div class="line">{@render status()}
      <!-- Asleep: Wake, the thing to do, where the address would be. -->
      {#if asleep && onWake && !item.waking}
        <button class="wake" type="button" aria-label={t('commandWake', { name: item.name })} onclick={onWake}><Icon name="lightning" size={14} />{t('commonWake')}</button>
      {:else if meta}<span class="meta">{meta}</span>{/if}
    </div>
    {#if item.owner}<span class="owner">{item.owner}</span>{/if}
    {@render tags()}
    {#if extra}{@render extra(item)}{/if}
  </article>
{:else if view === 'list'}
  <div class="row" class:picked role="listitem" draggable={drag ? 'true' : undefined}
    ondragstart={drag ? (e) => { e.dataTransfer.effectAllowed = 'move'; e.dataTransfer.setData('text/plain', item.name); drag.start(); } : undefined}
    ondragend={drag ? () => drag.end() : undefined}>
    {@render pick()}
    <button type="button" class="thumb" class:ping class:asleep class:off class:blank={(!picture && !preview) || off} aria-label={actionFor} disabled={!can} onclick={(e) => { lensFrom(e.currentTarget); onConnect(); }}>
      {#if picture && !off}<img src={picture} alt="" loading="lazy" decoding="async">{:else if preview && !off}{@render term(true)}{:else}{@render mark(28)}{/if}
    </button>
    <div class="text">
      <div class="nm">{@render name()}<span class="kind-word">{@render syncMark(12)}{KINDS[item.kind] ?? item.kind}</span></div>
      <div class="line">{@render status()}{#if meta}<span class="meta">{meta}</span>{/if}</div>
      {#if item.owner}<span class="owner">{item.owner}</span>{/if}
      {@render tags()}
      {#if extra}{@render extra(item)}{/if}
    </div>
    <div class="acts">
      {#if asleep && onWake && !item.waking}
        <button class="icon" type="button" title={t('commonWake')} aria-label={t('commandWake', { name: item.name })} onclick={onWake}><Icon name="lightning" size={18} /></button>
      {/if}
      <MenuButton label={t('computersMoreFor', { name: item.name })} items={menu} />
    </div>
  </div>
{:else}
  <!-- Dragging is the mouse's shortcut; the keyboard has Move to Group in
       its menu and the selection. -->
  <!-- svelte-ignore a11y_interactive_supports_focus -->
  <div class="compact" class:picked class:selecting role="row" draggable={drag ? 'true' : undefined}
    ondragstart={drag ? (e) => { e.dataTransfer.effectAllowed = 'move'; e.dataTransfer.setData('text/plain', item.name); drag.start(); } : undefined}
    ondragend={drag ? () => drag.end() : undefined}>
    {#if selecting}<span class="c-pick" role="cell">{@render pick()}</span>{/if}
    <span class="c-name" role="cell">{@render mark(22)}<span class="c-stack">{@render name()}{#if item.owner}<span class="owner">{item.owner}</span>{/if}</span></span>
    <span class="kind-word" role="cell">{@render syncMark(12)}{KINDS[item.kind] ?? item.kind}</span>
    <span class="meta" role="cell">{meta}</span>
    <span class="c-status" role="cell">{@render status()}</span>
    <span class="meta" role="cell">{item.lastSeen ?? ''}</span>
    <span class="acts" role="cell">
      {#if asleep && onWake && !item.waking}
        <button class="icon" type="button" title={t('commonWake')} aria-label={t('commandWake', { name: item.name })} onclick={onWake}><Icon name="lightning" size={18} /></button>
      {:else if can && !toPage}
        <button class="button small" type="button" onclick={onConnect}>{t('commonConnect')}</button>
      {/if}
      <MenuButton label={t('computersMoreFor', { name: item.name })} items={menu} />
    </span>
  </div>
{/if}

<style>
  /* Grid: the lens. */
  .card { position: relative; display: flex; flex-direction: column; gap: 6px; min-width: 0; }
  .lens { position: relative; display: grid; place-items: center; width: 100%; aspect-ratio: 16 / 10; padding: 0; overflow: hidden;
    border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surround); color: var(--text-3); cursor: pointer;
    transition: border-color var(--quick) var(--ease); }
  .lens img { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; }
  .lens:disabled { cursor: default; }
  .lens:not(:disabled):hover, .lens:focus-visible { border-color: var(--accent); outline: 0; }
  /* Asleep: the last picture dimmed and moon-tinted; off: its system's mark. */
  .lens.asleep img, .thumb.asleep img { filter: grayscale(0.85) brightness(0.5); }
  .lens.asleep::after { content: ''; position: absolute; inset: 0; background: linear-gradient(180deg, color-mix(in srgb, var(--asleep) 18%, transparent), transparent); }
  .lens.off .mark, .lens.asleep .mark, .thumb.off :global(*), .thumb.asleep :global(*) { opacity: 0.6; }
  .mark { display: inline-flex; }
  /* No picture yet (or off): the system's mark on a quiet surface, never an
     empty black screen; black is only ever around a real picture. */
  .lens.blank, .thumb.blank { background: var(--high); }
  /* The last terminal screen: bottom-aligned lines on the field color,
     fading out toward the top (clear under the kind tag). */
  .term { position: absolute; inset: 0; display: flex; flex-direction: column; justify-content: flex-end; overflow: hidden;
    padding: 36px var(--s3) var(--s3); background: var(--field); font: 10.5px/1.3 var(--mono); color: var(--text-2); text-align: left; white-space: pre;
    mask-image: linear-gradient(180deg, transparent 0, transparent 12%, #000 50%); -webkit-mask-image: linear-gradient(180deg, transparent 0, transparent 12%, #000 50%); }
  .term.small { padding: var(--s1) 6px 5px; font-size: 6.5px; }
  .term .line { overflow: hidden; text-overflow: clip; flex: none; }
  .term .who { color: var(--online); }
  .term .where { color: var(--text-3); }
  .term .rest { color: var(--text); }
  .term .cur { color: var(--text-2); }
  .lens.blank .kind { background: var(--raised); color: var(--text-2); }
  .kind { position: absolute; top: 8px; right: 8px; padding: 1px 7px; border-radius: var(--r-sm); background: rgb(0 0 0 / 0.55);
    color: #fff; font-size: var(--fs-caption); font-weight: 600; }
  .corner { position: absolute; right: 8px; bottom: 8px; display: inline-flex; }
  .kind, .kind-word { display: inline-flex; align-items: center; gap: var(--s1); }
  .synced { display: inline-flex; }
  .hint { position: absolute; inset: 0; display: grid; place-items: center; background: rgb(0 0 0 / 0.35); opacity: 0;
    transition: opacity var(--quick) var(--ease); }
  .hint span { padding: 6px var(--s3); border-radius: var(--r-md); background: var(--accent-fill); color: var(--on-accent); font-weight: 700; font-size: var(--fs-meta); }
  .lens.asleep .hint span { background: var(--asleep); color: var(--canvas); }
  .lens:not(:disabled):hover .hint, .lens:focus-visible .hint { opacity: 1; }
  /* Woken or just joined: one ring of light, in the status's green, its
     border holding the green until it's gone, as the app's. */
  .lens.ping, .thumb.ping { animation: ping 1.2s ease-out 1; }
  @keyframes ping {
    from { box-shadow: 0 0 0 0 color-mix(in srgb, var(--online) 55%, transparent); border-color: var(--online); }
    to { box-shadow: 0 0 0 18px transparent; border-color: var(--online); }
  }
  @media (prefers-reduced-motion: reduce) { .hint, .lens { transition: none; } .lens.ping, .thumb.ping { animation: none; } }
  /* Ticked from a corner: there on hover or focus, and while choosing. */
  .card .pickhit { position: absolute; top: 8px; left: 8px; z-index: 1; }
  .card .pick { opacity: 0; }
  .card:hover .pick, .card:focus-within .pick, .card.selecting .pick, .card.picked .pick { opacity: 1; }
  /* A touch screen has no hover: only while choosing. */
  @media (hover: none) { .card:not(.selecting):not(.picked) .pickhit { display: none; } }
  .pickhit { position: relative; display: inline-flex; flex: none; cursor: pointer; }
  @media (pointer: coarse) { .pickhit::after { content: ''; position: absolute; inset: -13px; } }
  .card.picked .lens { border-color: var(--accent); box-shadow: 0 0 0 2px var(--accent-muted); }
  .nm { display: flex; align-items: center; gap: 6px; min-width: 0; }
  .nmrow { display: inline-flex; align-items: center; gap: 6px; min-width: 0; }
  .nm .end { margin-left: auto; }
  .name { min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-weight: 600; font-size: var(--fs-body); color: inherit; text-decoration: none; }
  a.name:hover { color: var(--accent); }
  .star { display: inline-flex; color: var(--accent); flex: none; }
  .line { display: flex; align-items: center; gap: var(--s2); min-width: 0; font-size: var(--fs-meta); }
  /* A long one ("In Use by Jodie Rivera (Pixel 11 Pro Fold)") ends in
     "..." inside the card, as the app's does, rather than running on into
     the next card; all of it is in its tooltip. */
  .st { display: inline-flex; align-items: center; gap: 7px; min-width: 0; color: var(--text-2); font-weight: 600; white-space: nowrap;
    transition: color var(--move) var(--ease); }
  .st .word { min-width: 0; overflow: hidden; text-overflow: ellipsis; }
  .st.on { color: var(--online); }
  .st.sleep { color: var(--asleep); }
  .meta { margin-left: auto; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; color: var(--text-3);
    font-variant-numeric: tabular-nums; }
  /* A long address gives way first: the status beside it is cut only once
     the address is gone (it read "O..." for Offline). The app's card does
     the same (status first, the address in what's left). */
  .line .st { flex-shrink: 0; max-width: 100%; }
  .wake { margin-left: auto; display: inline-flex; align-items: center; gap: var(--s1); padding: 0 var(--s1); border: 0; border-radius: var(--r-sm);
    background: none; color: var(--accent); font: inherit; font-size: var(--fs-meta); font-weight: 600; cursor: pointer; }
  .wake:hover { text-decoration: underline; }
  /* The asleep card's one action: a finger's worth on a touch screen, the
     line itself no taller (as the app's). */
  @media (pointer: coarse) { .wake { min-height: var(--min-tap); min-width: var(--min-tap); margin-block: -12px; padding-inline: var(--s2); justify-content: center; } }
  .owner { font-size: var(--fs-meta); color: var(--text-2); overflow-wrap: anywhere; }
  .tags { display: flex; flex-wrap: wrap; gap: var(--s1); }
  .tag { padding: 1px 7px; border: 0; border-radius: var(--r-sm); background: var(--high); color: var(--text-2); font: inherit; font-size: var(--fs-caption); cursor: pointer; }
  .tag:hover { color: var(--text); }
  .tag.on { background: var(--accent-muted); color: var(--accent); }
  .pick { flex: none; width: 18px; height: 18px; margin: 0; accent-color: var(--accent-fill); cursor: pointer; }
  span.pick { display: inline-block; }
  .glyph { display: inline-grid; place-items: center; color: var(--text-3); }

  /* List: the app's phone row. */
  .row { display: flex; align-items: center; gap: var(--s3); padding: 10px 6px; border-bottom: 1px solid var(--border); min-width: 0; }
  /* Under the pointer a wash, picked the accent's, both over the move
     token, as the app's rows. */
  .row, .compact { transition: background-color var(--move) var(--ease); }
  .row:hover, .compact:hover { background: var(--raised); }
  .row.picked { background: var(--accent-muted); }
  @media (prefers-reduced-motion: reduce) { .row, .compact { transition: none; } }
  .thumb { position: relative; flex: none; display: grid; place-items: center; width: 92px; aspect-ratio: 16 / 10; padding: 0; overflow: hidden;
    border: 1px solid var(--border); border-radius: var(--r-sm); background: var(--surround); cursor: pointer; }
  .thumb img { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; }
  .thumb:disabled { cursor: default; }
  .thumb:not(:disabled):hover, .thumb:focus-visible { border-color: var(--accent); outline: 0; }
  .text { display: flex; flex-direction: column; gap: 3px; min-width: 0; flex: 1; }
  .text .meta { margin-left: 0; }
  .kind-word { flex: none; font-size: var(--fs-caption); font-weight: 600; color: var(--text-3); }
  .nm .kind-word { margin-left: auto; }
  .acts { display: flex; align-items: center; gap: 2px; flex: none; }
  .icon { display: inline-flex; align-items: center; justify-content: center; padding: var(--s2); border: 0; border-radius: var(--r-sm);
    background: transparent; color: var(--accent); cursor: pointer; }
  .icon:hover { background: var(--high); }

  /* Compact: one line, the columns the old table had. */
  .compact { display: grid; grid-template-columns: 26px minmax(200px, 2.4fr) 64px minmax(0, 1.6fr) minmax(0, 1.3fr) minmax(80px, 0.8fr) 140px;
    align-items: center; gap: 14px; min-height: 52px; padding: 0 14px; border-bottom: 1px solid var(--border); font-size: var(--fs-body); }
  /* No box column until choosing, as the app's. */
  .compact:not(.selecting) { grid-template-columns: minmax(200px, 2.4fr) 64px minmax(0, 1.6fr) minmax(0, 1.3fr) minmax(80px, 0.8fr) 140px; }
  .compact.picked { background: var(--accent-muted); }
  /* Its kind as a pill, as the app's. */
  .compact .kind-word { justify-self: start; padding: 1px 7px; border: 1px solid var(--border-strong); border-radius: var(--r-sm); color: var(--text-2); }
  .compact .meta { margin-left: 0; }
  .c-name { display: flex; align-items: center; gap: 10px; min-width: 0; }
  .c-status { display: flex; min-width: 0; }
  .c-stack { display: flex; flex-direction: column; min-width: 0; }
  .compact .acts { justify-content: flex-end; }
  @media (max-width: 900px) {
    .compact { grid-template-columns: 24px minmax(0, 1fr) auto; }
    .compact:not(.selecting) { grid-template-columns: minmax(0, 1fr) auto auto; }
    .compact.selecting > :nth-child(3), .compact.selecting > :nth-child(4), .compact.selecting > :nth-child(6) { display: none; }
    .compact.selecting > :nth-child(5) { grid-column: 2; }
    .compact:not(.selecting) > :nth-child(2), .compact:not(.selecting) > :nth-child(3), .compact:not(.selecting) > :nth-child(5) { display: none; }
  }
</style>
