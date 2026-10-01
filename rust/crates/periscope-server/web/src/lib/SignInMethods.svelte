<!-- Account > Sign-In Methods: the email address a provider can find you
     by, and the providers you can sign in with. -->
<script>
  import { api } from './api.js';

  let info = $state(null);
  let email = $state('');
  let saved = $state('');
  let error = $state('');
  let busy = $state(false);

  async function load() {
    try {
      info = await api('GET', '/me/sso');
      email = info.email ?? '';
    } catch (e) {
      error = e.message;
    }
  }
  $effect(() => {
    load();
    // Back from adding one at the provider.
    const q = new URLSearchParams(location.search);
    if (q.has('sso_error')) error = q.get('sso_error');
    if (q.has('linked')) saved = 'Added.';
    if (q.has('sso_error') || q.has('linked')) history.replaceState(null, '', location.pathname);
  });

  async function saveEmail(e) {
    e.preventDefault();
    busy = true;
    error = '';
    saved = '';
    try {
      await api('PUT', '/me/email', { email });
      saved = 'Saved.';
      await load();
    } catch (err) {
      error = err.message;
    }
    busy = false;
  }

  async function unlink(p) {
    error = '';
    saved = '';
    try {
      await api('DELETE', `/me/sso/${p.id}`);
      await load();
    } catch (e) {
      error = e.message;
    }
  }

  const unlinked = $derived((info?.available ?? []).filter((a) => !info.links.some((l) => l.id === a.id)));
</script>

{#if info}
  <section class="card" aria-labelledby="signin">
    <h2 id="signin">{info.available.length || info.links.length ? 'Email and Sign-In Methods' : 'Email'}</h2>
    <p class="muted">
      Your email address is where a forgotten password's reset link goes{info.available.length || info.links.length ? ", and how a sign-in provider finds you once it says the address is verified" : ''}. Only admins here see it.
    </p>
    <form class="mail" onsubmit={saveEmail}>
      <div class="field">
        <label for="my-email">Email Address</label>
        <input id="my-email" type="email" bind:value={email} autocomplete="email" maxlength="120">
      </div>
      <button class="button" disabled={busy || email.trim() === (info.email ?? '')}>Save</button>
    </form>

    {#if info.links.length}
      <ul class="list">
        {#each info.links as l (l.id)}
          <li><span>{#if l.logo}<img class="logo" src="/sso/{l.logo}.svg" alt="" width="18" height="18" />{/if}<b>{l.name}</b>{#if l.email}<span class="sub"> {l.email}</span>{/if}</span>
            <button class="button small" type="button" onclick={() => unlink(l)}>Remove</button></li>
        {/each}
      </ul>
    {/if}
    {#if unlinked.length}
      <div class="add">
        {#each unlinked as a (a.id)}
          <a class="button" href="/auth/oidc/{a.id}/start?link=1">{#if a.logo}<img class="logo" src="/sso/{a.logo}.svg" alt="" width="18" height="18" />{/if}Add {a.name}</a>
        {/each}
      </div>
    {/if}
    {#if saved}<p class="saved" role="status">{saved}</p>{/if}
    {#if error}<p class="error" role="alert">{error}</p>{/if}
  </section>
{/if}

<style>
  .card { display: flex; flex-direction: column; gap: 16px; padding: 24px; border: 1px solid var(--border); border-radius: 14px;
    background: var(--surface); }
  .mail { display: flex; gap: 10px; align-items: flex-end; }
  .field { display: flex; flex-direction: column; gap: 8px; flex: 1; font-size: 13px; font-weight: 600; }
  .field input { height: 46px; padding: 0 14px; border-radius: var(--radius); border: 1px solid var(--border-strong);
    background: var(--surface); color: var(--text); font-size: 15px; font-weight: 400; }
  .list { margin: 0; padding: 0; list-style: none; border: 1px solid var(--border); border-radius: var(--radius); }
  .list li { display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 10px 14px; border-bottom: 1px solid var(--border); }
  .list li:last-child { border-bottom: 0; }
  .sub { color: var(--text-2); font-size: 13px; }
  .add { display: flex; gap: 8px; flex-wrap: wrap; }
  .saved { margin: 0; color: var(--online); font-size: 14px; }
  .button.small { height: 34px; padding: 0 14px; font-size: 14px; }
</style>
