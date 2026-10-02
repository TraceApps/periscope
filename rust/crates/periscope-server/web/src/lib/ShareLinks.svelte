<!-- A computer's share links: a time-limited link to watch it with no
     account (watch only; the computer asks first unless that's turned off). -->
<script>
  import { api } from './api.js';
  import { until } from './time.js';
  import Copy from './Copy.svelte';

  let { id, name } = $props();
  let links = $state([]);
  let minutes = $state(60);
  let uses = $state('');
  let ask = $state(true);
  let made = $state(null);
  let error = $state('');
  let busy = $state(false);

  async function load() {
    try {
      links = (await api('GET', `/devices/${id}/share-links`)).links;
    } catch (e) {
      error = e.message;
    }
  }
  $effect(() => { load(); });

  async function make(e) {
    e.preventDefault();
    busy = true;
    error = '';
    try {
      made = await api('POST', `/devices/${id}/share-links`, {
        minutes: Number(minutes),
        uses: uses === '' ? null : Number(uses),
        ask,
      });
      await load();
    } catch (err) {
      error = err.message;
    }
    busy = false;
  }

  async function revoke(token) {
    try {
      await api('DELETE', `/share-links/${token}`);
      if (made?.token === token) made = null;
      await load();
    } catch (e) {
      error = e.message;
    }
  }
</script>

<section class="card" aria-labelledby="share-links">
  <h2 id="share-links">Share Link</h2>
  <p class="muted small">
    A link to watch {name}, for someone with no account. They see the screen and can't touch it. It stops working when time is up, and a session made through it ends then.
  </p>
  <form onsubmit={make}>
    <div class="grid">
      <div class="field">
        <label for="share-for">Works For</label>
        <select id="share-for" bind:value={minutes}>
          <option value={15}>15 minutes</option>
          <option value={60}>1 hour</option>
          <option value={480}>8 hours</option>
          <option value={1440}>1 day</option>
          <option value={10080}>7 days</option>
        </select>
      </div>
      <div class="field">
        <label for="share-uses">Opens (Optional)</label>
        <input id="share-uses" type="number" min="1" max="1000" placeholder="Any number" bind:value={uses}>
      </div>
    </div>
    <label class="switch">
      <input type="checkbox" class="toggle" bind:checked={ask}>
      <span><b>Ask at the computer first</b><span class="muted small">Someone there allows each viewer. Turn it off for a computer nobody sits at.</span></span>
    </label>
    <div><button class="button primary small" disabled={busy}>Make a Link</button></div>
  </form>
  {#if made}
    <Copy label="New Link" value={made.url} />
  {/if}
  {#if links.length}
    <ul class="list">
      {#each links as l (l.token)}
        <li>
          <span><span class="mono">…{l.token.slice(-6)}</span><span class="muted small"> {until(l.expires)}{l.uses_left != null ? `, ${l.uses_left} left` : ''}{l.ask ? '' : ', no asking'} · by {l.by}</span></span>
          <button class="button small" type="button" onclick={() => revoke(l.token)}>Turn Off</button>
        </li>
      {/each}
    </ul>
  {/if}
  {#if error}<p class="error" role="alert">{error}</p>{/if}
</section>

<style>
  .card { display: flex; flex-direction: column; gap: 14px; padding: 24px; border: 1px solid var(--border); border-radius: 14px; background: var(--surface); }
  h2 { margin: 0 0 14px; font-size: 13px; font-weight: 600; letter-spacing: 0.6px; text-transform: uppercase; color: var(--text-3); }
  form { display: flex; flex-direction: column; gap: 14px; }
  .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(160px, 1fr)); gap: 12px; }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: 13px; font-weight: 600; }
  .field select, .field input { height: 42px; padding: 0 12px; border-radius: var(--radius); border: 1px solid var(--border-strong);
    background: var(--surface); color: var(--text); font-size: 15px; font-weight: 400; }
  .switch { display: flex; gap: 12px; align-items: flex-start; cursor: pointer; }
  .switch .toggle { margin-top: 3px; flex: none; }
  .switch > span { display: flex; flex-direction: column; gap: 2px; font-size: 14px; }
  .list { margin: 0; padding: 0; list-style: none; border: 1px solid var(--border); border-radius: var(--radius); }
  .list li { display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 10px 14px; border-bottom: 1px solid var(--border); }
  .list li:last-child { border-bottom: 0; }
  .mono { font-family: var(--mono); font-size: 13px; }
  .small { font-size: 13px; }
  .button.small { height: 34px; padding: 0 14px; font-size: 14px; white-space: nowrap; flex: none; }
</style>
