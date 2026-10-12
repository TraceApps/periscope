<!-- Server > Single Sign-On: the providers people may sign in with, and
     whether passwords are still allowed beside them. -->
<script>
  import { t } from './i18n.js';
  import { api } from './api.js';
  import Icon from './Icon.svelte';
  import SsoDialog from './SsoDialog.svelte';

  let data = $state(null);
  let error = $state('');
  let dialog = $state(null);
  let busy = $state(false);

  async function load() {
    try {
      data = await api('GET', '/oidc/providers');
    } catch (e) {
      error = e.message;
    }
  }
  $effect(() => {
    load();
  });

  async function setPasswords(on) {
    busy = true;
    error = '';
    try {
      await api('PUT', '/oidc/password-login', { on });
      await load();
    } catch (e) {
      error = e.message;
      await load();
    }
    busy = false;
  }
</script>

<section class="card" aria-labelledby="sso">
  <h2 id="sso">Single Sign-On</h2>
  <p class="muted">Let people sign in with an account they already have: Authentik, Authelia, Keycloak, Pocket ID, Google, or any provider that speaks OpenID Connect.</p>

  {#if data}
    {#if data.providers.length}
      <ul class="list">
        {#each data.providers as p (p.id)}
          <li>
            <span class="stack">
              <span class="name">{#if p.logo}<img class="logo" src="/sso/{p.logo}.svg" alt="" width="18" height="18" />{/if}{p.name}{#if !p.enabled}<span class="off">Off</span>{/if}</span>
              <span class="sub">{p.issuer}</span>
              <span class="sub">
                {p.link_by_email ? 'Links by verified email' : 'Linked by hand only'}{p.auto_register ? ' · adds new people' : ''}{p.admin_claim ? ` · admins by ${p.admin_claim}` : ''}
              </span>
            </span>
            {#if p.locked}
              <span class="env" title="Set by PERISCOPE_OIDC_... in the server's environment">Set by the environment</span>
            {:else}
              <button class="icon" type="button" aria-label="Edit {p.name}" title="Edit Provider" onclick={() => (dialog = p)}><Icon name="pencil-simple" size={18} /></button>
            {/if}
          </li>
        {/each}
      </ul>
      <label class="row">
        <!-- On: passwords work, as the app's switch (never a switch named
             for turning something off). -->
        <input type="checkbox" role="switch" class="toggle" checked={data.password_login !== false} disabled={busy || data.password_login_locked}
          onchange={(e) => setPasswords(e.currentTarget.checked)}>
        <span><b>{t('adminPasswordLogin')}</b>
          <span class="hint">{data.password_login_locked ? t('adminPasswordLoginLocked') : t('adminPasswordLoginBody')}</span></span>
      </label>
    {:else}
      <p class="muted none">No providers yet.</p>
    {/if}
    <div class="end">
      <button class="button primary" type="button" onclick={() => (dialog = 'new')}><Icon name="plus" size={18} />Add Provider</button>
    </div>
  {/if}
  {#if error}<p class="error" role="alert">{error}</p>{/if}
</section>

{#if dialog}
  <SsoDialog provider={dialog === 'new' ? null : dialog} redirectUrl={data.redirect_url}
    onClose={(done) => { dialog = null; if (done) load(); }} />
{/if}

<style>
  .card { display: flex; flex-direction: column; gap: 16px; padding: 24px; border: 1px solid var(--border); border-radius: var(--r-md);
    background: var(--surface); }
  .list { margin: 0; padding: 0; list-style: none; display: flex; flex-direction: column; border: 1px solid var(--border);
    border-radius: var(--r-md); }
  .list li { display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 12px 14px; border-bottom: 1px solid var(--border); }
  .list li:last-child { border-bottom: 0; }
  .stack { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
  .name { font-weight: 600; display: flex; gap: 8px; align-items: center; }
  .off { font-size: 12px; padding: 1px 7px; border-radius: var(--r-sm); background: var(--raised); color: var(--text-3); }
  .sub { font-size: 13px; color: var(--text-2); overflow: hidden; text-overflow: ellipsis; }
  .icon { display: inline-flex; padding: 8px; border: 0; border-radius: var(--r-sm); background: transparent; color: var(--text-3); cursor: pointer; }
  .icon:hover { background: var(--high); color: var(--text); }
  /* The switch on the right, as everywhere (the app's too). */
  .row { display: flex; flex-direction: row-reverse; justify-content: space-between; gap: 14px; align-items: flex-start; cursor: pointer; font-size: 14px; }
  .row .toggle { margin-top: 2px; flex: none; }
  .hint { display: block; font-size: 13px; color: var(--text-3); }
  .end { display: flex; justify-content: flex-end; }
  .none { margin: 0; }
  .env { flex-shrink: 0; font-size: 12px; font-weight: 500; padding: 1px 7px; border-radius: var(--r-sm); background: var(--high); color: var(--text-2); }
</style>
