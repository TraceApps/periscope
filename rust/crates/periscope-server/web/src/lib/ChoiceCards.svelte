<!-- A choice of two or three where each needs its explanation in view (an
     invite's role, how a deploy key's computers are reached, the password
     policy), as the app's ChoiceCards (lib/core/widgets/choice_cards.dart):
     a legend, then a card per choice with a radio mark, its name and a line
     on what it does; the chosen one on the accent. Real radios underneath,
     so arrow keys move between them.

     options: [{ value, title, body }]. onchange(value): a new choice. -->
<script>
  let { options, value, onchange, legend = '', disabled = false } = $props();
  const name = `choice-${Math.random().toString(36).slice(2)}`;
</script>

<fieldset class="choice-cards" {disabled}>
  {#if legend}<legend>{legend}</legend>{/if}
  {#each options as o (o.value)}
    <label class="card" class:on={o.value === value}>
      <input type="radio" {name} value={o.value} checked={o.value === value} onchange={() => onchange(o.value)}>
      <span class="mark" aria-hidden="true"></span>
      <span class="words"><strong>{o.title}</strong><span class="body">{o.body}</span></span>
    </label>
  {/each}
</fieldset>

<style>
  .choice-cards { display: flex; flex-direction: column; gap: var(--s2); margin: 0; padding: 0; border: 0; min-width: 0; }
  legend { margin-bottom: var(--s2); padding: 0; font-size: var(--fs-meta); font-weight: 600; }
  .card { position: relative; display: flex; align-items: flex-start; gap: var(--s3); padding: var(--s3) 14px var(--s3) var(--s3);
    border-radius: var(--r-md); border: 1px solid var(--border-strong); background: var(--surface); cursor: pointer;
    transition: background var(--quick) var(--ease), border-color var(--quick) var(--ease); }
  @media (prefers-reduced-motion: reduce) { .card { transition: none; } }
  .card:hover:not(.on) { border-color: var(--border-hover); }
  .card input { position: absolute; opacity: 0; pointer-events: none; }
  .card.on { border-color: var(--accent); background: var(--accent-muted); }
  .card:has(input:focus-visible) { outline: 2px solid var(--accent); outline-offset: 2px; }
  .mark { flex: none; display: inline-flex; align-items: center; justify-content: center; width: 18px; height: 18px; margin-top: 2px;
    border-radius: 50%; border: 1.5px solid var(--border-hover); box-sizing: border-box; }
  .on .mark { border-color: var(--accent); }
  .on .mark::after { content: ''; width: 8px; height: 8px; border-radius: 50%; background: var(--accent); }
  .words { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
  strong { font-size: var(--fs-body); font-weight: 600; }
  .body { font-size: var(--fs-meta); color: var(--text-2); }
  fieldset:disabled .card { cursor: default; opacity: 0.6; }
</style>
