<!-- Server > Single Sign-On: the providers people may sign in with, and
     whether passwords are still allowed beside them. -->
<script>
  import { t } from './i18n.js';
  import { api } from './api.js';
  import Icon from './Icon.svelte';
  import SsoDialog from './SsoDialog.svelte';
  import Spinner from './Spinner.svelte';
  import LoadError from './LoadError.svelte';

  let data = $state(null);
  let error = $state('');
  let loadError = $state('');
  let dialog = $state(null);
  let busy = $state(false);

  async function load() {
    try {
      data = await api('GET', '/oidc/providers');
      loadError = '';
    } catch (e) {
      if (data) error = e.message;
      else loadError = e.message;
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

<section class="card panel" aria-labelledby="sso">
  <h2 id="sso">{t('adminSso')}</h2>
  <p class="muted">{data ? t('adminSsoBody', { redirect: data.redirect_url }) : ''}</p>

  {#if data}
    {#if data.providers.length}
      <ul class="list">
        {#each data.providers as p (p.id)}
          <li>
            <span class="stack">
              <span class="name">{#if p.logo}<img class="logo" src="/sso/{p.logo}.svg" alt="" width="18" height="18" />{/if}{p.name}{#if !p.enabled}<span class="off">{t('adminSsoOff')}</span>{/if}</span>
              <span class="sub">{p.issuer}</span>
              <span class="sub">
                {[p.link_by_email ? t('adminSsoLinksByEmail') : t('adminSsoLinkedByHand'), p.auto_register ? t('adminSsoAddsPeople') : '', p.admin_claim ? t('adminSsoAdminsBy', { claim: p.admin_claim }) : ''].filter(Boolean).join(' · ')}
              </span>
            </span>
            {#if p.locked}
              <span class="env" title={t('adminSsoLockedTip')}>{t('adminSsoLocked')}</span>
            {:else}
              <button class="icon" type="button" aria-label={t('adminSsoEditName', { name: p.name })} title={t('adminSsoEdit')} onclick={() => (dialog = p)}><Icon name="pencil-simple" size={18} /></button>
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
      <p class="muted none">{t('adminSsoNone')}</p>
    {/if}
    <div class="end">
      <button class="button primary" type="button" onclick={() => (dialog = 'new')}><Icon name="plus" size={18} />{t('adminSsoAdd')}</button>
    </div>
  {:else if loadError}
    <LoadError error={loadError} onRetry={load} />
  {:else}
    <Spinner />
  {/if}
  {#if error}<p class="error" role="alert">{error}</p>{/if}
</section>

{#if dialog}
  <SsoDialog provider={dialog === 'new' ? null : dialog} redirectUrl={data.redirect_url}
    onClose={(done) => { dialog = null; if (done) load(); }} />
{/if}

<style>
  .list { margin: 0; padding: 0; list-style: none; display: flex; flex-direction: column; border: 1px solid var(--border);
    border-radius: var(--r-md); }
  .list li { display: flex; align-items: center; justify-content: space-between; gap: var(--s3); padding: var(--s3) 14px; border-bottom: 1px solid var(--border); }
  .list li:last-child { border-bottom: 0; }
  .stack { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
  .name { font-weight: 600; display: flex; gap: var(--s2); align-items: center; }
  .off { font-size: var(--fs-caption); padding: 1px 7px; border-radius: var(--r-sm); background: var(--raised); color: var(--text-3); }
  .sub { font-size: var(--fs-meta); color: var(--text-2); overflow: hidden; text-overflow: ellipsis; }
  .icon { display: inline-flex; padding: var(--s2); border: 0; border-radius: var(--r-sm); background: transparent; color: var(--text-3); cursor: pointer; }
  .icon:hover { background: var(--high); color: var(--text); }
  /* The switch on the right, as everywhere (the app's too). */
  .row { display: flex; flex-direction: row-reverse; justify-content: space-between; gap: 14px; align-items: flex-start; cursor: pointer; font-size: var(--fs-body); }
  .row .toggle { margin-top: 2px; flex: none; }
  .hint { display: block; font-size: var(--fs-meta); color: var(--text-3); }
  .end { display: flex; justify-content: flex-end; }
  .none { margin: 0; }
  .env { flex-shrink: 0; font-size: var(--fs-caption); font-weight: 500; padding: 1px 7px; border-radius: var(--r-sm); background: var(--high); color: var(--text-2); }
</style>
