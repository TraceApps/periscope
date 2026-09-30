<!-- Adding a computer: pick where it goes and how it's reached, get a
     one-time install link, and watch for the computer to join. -->
<script>
  import { api } from '../lib/api.js';
  import Copy from '../lib/Copy.svelte';
  import Icon from '../lib/Icon.svelte';
  import { until } from '../lib/time.js';

  let { user, onClose } = $props();

  // Many computers are a deploy key's job, on the Deploy page (admins).
  function toDeploy() {
    dialog.close();
    history.pushState(null, '', '/deploy');
    dispatchEvent(new PopStateEvent('popstate'));
  }

  let where = $state('this');
  let group = $state('Home');
  let access = $state('unattended');
  let link = $state(null);
  let joined = $state(null);
  let busy = $state(false);
  let error = $state('');
  let dialog;

  $effect(() => {
    dialog.showModal();
  });

  async function make(e) {
    e.preventDefault();
    busy = true;
    error = '';
    try {
      link = await api('POST', '/join-links', { group, access });
    } catch (err) {
      error = err.message;
    }
    busy = false;
  }

  // Watches for the computer joining, while the link is up.
  $effect(() => {
    if (!link || joined) return;
    const token = link.token;
    const every = setInterval(async () => {
      try {
        const status = await api('GET', `/join-links/${token}`);
        if (status.joined) joined = status.joined;
      } catch {}
    }, 2000);
    return () => clearInterval(every);
  });

  const expires = $derived(link ? until(link.expires) : '');
</script>

<dialog bind:this={dialog} onclose={onClose} aria-labelledby="add-title">
  <header>
    <h2 id="add-title">{joined ? 'Computer Added' : 'Add a Device'}</h2>
    <button class="close" type="button" aria-label="Close" onclick={() => dialog.close()}><Icon name="close" /></button>
  </header>

  {#if joined}
    <div class="done">
      <span class="tick"><Icon name="check" size={28} /></span>
      <p><strong>{joined}</strong> joined and is in your devices now.</p>
      <p class="muted">Its agent starts with the desktop from now on, so it's there whenever the computer is on.</p>
    </div>
    <footer><button class="button primary" type="button" onclick={() => dialog.close()}>Done</button></footer>
  {:else if link}
    <div class="body">
      {#if where === 'this'}
        <p class="muted">Paste this into a terminal on this computer. It downloads the agent, joins this server and starts it with your desktop.</p>
        <Copy label="Install Command" value={link.command} />
        <Copy label="Or Open This Link" value={link.url} />
      {:else}
        <p class="muted">Send this link to the other computer, or open it there. The page it opens walks through the rest.</p>
        <Copy label="Install Link" value={link.url} />
        <Copy label="Or Run This There" value={link.command} />
      {/if}
      <p class="hint">Works once, for one computer, {expires}.</p>
      <div class="waiting" role="status">
        <span class="pulse"></span>Waiting for the computer to join…
      </div>
    </div>
    <footer><button class="button" type="button" onclick={() => dialog.close()}>Close</button></footer>
  {:else}
    <form class="body" onsubmit={make}>
      <div class="tabs" role="radiogroup" aria-label="Which computer">
        <label class:on={where === 'this'}><input type="radio" bind:group={where} value="this">This Computer</label>
        <label class:on={where === 'other'}><input type="radio" bind:group={where} value="other">Another Computer</label>
        {#if user?.role === 'admin'}
          <label class:on={where === 'many'}><input type="radio" bind:group={where} value="many">Many Computers</label>
        {:else}
          <label class="later" title="An admin adds many at once"><input type="radio" disabled><span>Many Computers</span><span class="soon">Admins</span></label>
        {/if}
      </div>

      {#if where === 'many'}
        <p class="muted">
          A deploy key adds any number of computers with one install command, for a script or everyone's laptops. Make one on
          the Deploy page, where you can also limit how many computers and for how long.
        </p>
      {:else}
      <div class="field">
        <label for="group">Group</label>
        <input id="group" bind:value={group} maxlength="60" autocomplete="off">
        <span class="hint">Groups keep devices together: Home, Office, Family.</span>
      </div>

      <fieldset>
        <legend>When Someone Connects</legend>
        <label class="choice" class:on={access === 'unattended'}>
          <input type="radio" bind:group={access} value="unattended">
          <span><strong>Connect Right Away</strong><span class="muted">For your own computers: no one needs to be there.</span></span>
        </label>
        <label class="choice" class:on={access === 'ask'}>
          <input type="radio" bind:group={access} value="ask">
          <span><strong>Ask Every Time</strong><span class="muted">Whoever's at the computer lets each connection in.</span></span>
        </label>
      </fieldset>

      {/if}
      {#if error}<p class="error" role="alert">{error}</p>{/if}
      <footer>
        <button class="button" type="button" onclick={() => dialog.close()}>Cancel</button>
        {#if where === 'many'}
          <button class="button primary" type="button" onclick={toDeploy}>Open Deploy</button>
        {:else}
          <button class="button primary" type="submit" disabled={busy}><Icon name="link" size={18} />Make Install Link</button>
        {/if}
      </footer>
    </form>
  {/if}
</dialog>

<style>
  dialog { width: min(560px, calc(100vw - 32px)); padding: 0; border: 1px solid var(--border-strong); border-radius: 16px;
    background: var(--raised); color: var(--text); }
  dialog::backdrop { background: rgb(3 5 8 / 0.7); }
  header { display: flex; align-items: center; justify-content: space-between; padding: 20px 24px 0; }
  .close { display: inline-flex; padding: 8px; margin-right: -8px; border: 0; border-radius: 8px; background: transparent;
    color: var(--text-2); cursor: pointer; }
  .close:hover { background: var(--high); color: var(--text); }
  .body { display: flex; flex-direction: column; gap: 20px; padding: 20px 24px 0; }
  footer { display: flex; justify-content: flex-end; gap: 10px; padding: 24px; }
  form footer { padding: 4px 0 24px; }
  .tabs { display: grid; grid-template-columns: repeat(3, 1fr); gap: 4px; padding: 4px; border-radius: 12px;
    background: var(--surface); border: 1px solid var(--border); }
  .tabs label { position: relative; display: flex; align-items: center; justify-content: center; gap: 6px; min-height: 40px;
    padding: 0 8px; border-radius: 8px; font-size: 14px; font-weight: 500; color: var(--text-2); cursor: pointer; text-align: center; }
  .tabs label.on { background: var(--high); color: var(--text); font-weight: 600; }
  .tabs label.later { flex-direction: column; gap: 2px; cursor: default; color: var(--text-3); line-height: 1.2; }
  .tabs label:has(input:focus-visible) { outline: 2px solid var(--accent); outline-offset: -2px; }
  .tabs input, .choice input { position: absolute; opacity: 0; pointer-events: none; }
  .soon { font-size: 10.5px; line-height: 1.5; font-weight: 600; padding: 1px 6px; border-radius: 6px; background: var(--border); color: var(--text-2); }
  fieldset { display: flex; flex-direction: column; gap: 8px; margin: 0; padding: 0; border: 0; }
  legend { margin-bottom: 8px; font-size: 13px; font-weight: 600; }
  .choice { position: relative; display: flex; padding: 12px 14px; border-radius: var(--radius); border: 1px solid var(--border-strong);
    background: var(--surface); cursor: pointer; }
  .choice > span { display: flex; flex-direction: column; gap: 2px; font-size: 14px; }
  .choice.on { border-color: var(--accent); background: var(--accent-muted); }
  .choice:has(input:focus-visible) { outline: 2px solid var(--accent); outline-offset: 2px; }
  .hint { font-size: 13px; color: var(--text-3); }
  .waiting { display: flex; align-items: center; gap: 10px; padding: 12px 14px; border-radius: var(--radius);
    background: var(--surface); color: var(--text-2); font-size: 14px; }
  .pulse { width: 8px; height: 8px; border-radius: 50%; background: var(--accent); animation: pulse 1.4s ease-in-out infinite; }
  @keyframes pulse { 50% { opacity: 0.25; } }
  @media (prefers-reduced-motion: reduce) { .pulse { animation: none; } }
  .done { display: flex; flex-direction: column; align-items: center; gap: 10px; padding: 28px 24px 0; text-align: center; }
  .tick { display: inline-flex; padding: 12px; border-radius: 50%; background: var(--accent-muted); color: var(--accent); }
</style>
