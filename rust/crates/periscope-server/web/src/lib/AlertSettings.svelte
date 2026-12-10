<!-- Server > Alerts: where a message goes when a watched computer has been
     offline a while, and when it's back. A computer is watched from its own
     page. Optional. -->
<script>
  import { t } from './i18n.js';
  import { api } from './api.js';
  import Select from './Select.svelte';
  import PasswordInput from './PasswordInput.svelte';
  import Spinner from './Spinner.svelte';
  import LoadError from './LoadError.svelte';
  import { toast } from './toast.svelte.js';

  // bare: in a phone's sheet (its title is the sheet's), without the
  // card; onSaved: after a save, as to close it.
  let { bare = false, onSaved = null } = $props();

  let loaded = $state(false);
  let locked = $state(false);
  let webhookSet = $state(false);
  let hint = $state('');
  let webhook = $state('');
  let changing = $state(false);
  let format = $state('generic');
  let tokenSet = $state(false);
  let token = $state('');
  let changingToken = $state(false);
  let topic = $state('');
  let email = $state(false);
  let emailPossible = $state(false);
  let grace = $state(5);
  let error = $state('');
  let loadError = $state('');
  let busy = $state(false);

  async function load() {
    try {
      const c = await api('GET', '/alerts');
      webhookSet = c.webhook_set;
      hint = c.webhook_hint ?? '';
      format = c.format;
      tokenSet = c.token_set;
      topic = c.topic;
      token = '';
      changingToken = false;
      email = c.email;
      emailPossible = c.email_possible;
      grace = c.grace_minutes;
      locked = c.locked;
      webhook = '';
      changing = false;
      loaded = true;
      loadError = '';
    } catch (e) {
      if (loaded) error = e.message;
      else loadError = e.message;
    }
  }
  $effect(() => {
    load();
  });

  async function save(e) {
    e?.preventDefault();
    busy = true;
    error = '';
    try {
      const body = { format, topic, email, grace_minutes: Number(grace) || 5 };
      if (changingToken) body.token = token;
      if (changing) body.webhook = webhook;
      await api('PUT', '/alerts', body);
      toast(t('manageSaved'));
      await load();
      if (e) onSaved?.();
    } catch (err) {
      error = err.message;
    }
    busy = false;
  }

  async function test() {
    busy = true;
    error = '';
    try {
      // What's typed is saved first, so the test is of what's shown.
      if (!locked) await save();
      const r = await api('POST', '/alerts/test');
      // As the app says it: sent, or why the webhook didn't take it.
      const hook = r.results.webhook;
      const mail = r.results.email;
      const failed = [
        ...(hook && hook !== 'ok' ? [t('adminAlertsTestFailed', { why: hook })] : []),
        ...(mail && mail !== 'sent' ? [t('adminAlertsTestEmailFailed', { why: mail })] : []),
      ];
      toast(failed.length ? failed.join(' ') : t('adminAlertsTestSent'), { error: failed.length > 0, ms: 6000 });
    } catch (err) {
      error = err.message;
    }
    busy = false;
  }
</script>

<section class={bare ? 'bare' : 'card panel'} aria-labelledby={bare ? null : 'alerts'}>
  {#if !bare}<h2 id="alerts">{t('adminAlerts')}</h2>{/if}
  <p class="muted">{t('adminAlertsBody')}</p>
  {#if locked}
    <p class="lock" role="status">{t('adminAlertsLocked')}</p>
  {/if}
  {#if loaded}
    <form onsubmit={save}>
      <div class="field">
        <label for="alert-hook">{format === 'ntfy' ? t('adminAlertsServerNtfy') : format === 'gotify' ? t('adminAlertsServerGotify') : format === 'apprise' ? t('adminAlertsServerApprise') : t('adminAlertsWebhook')}</label>
        {#if webhookSet && !changing}
          <div class="held">
            <input id="alert-hook" value={hint} readonly disabled>
            {#if !locked}<button class="button small" type="button" onclick={() => (changing = true)}>{t('adminEmailPassChange')}</button>{/if}
          </div>
        {:else}
          <input id="alert-hook" bind:value={webhook} placeholder={format === 'gotify' ? 'https://gotify.example.com' : format === 'apprise' ? 'https://apprise.example.com' : format === 'ntfy' ? 'https://ntfy.sh' : 'https://example.com/hook'} autocomplete="off" spellcheck="false" disabled={locked}>
        {/if}
      </div>
      <div class="field">
        <label for="alert-format">{t('adminAlertsFormat')}</label>
        <!-- A dropdown, as the app's: six don't fit a phone's row. -->
        <Select id="alert-format" label={t('adminAlertsFormat')} value={format} disabled={locked} onchange={(v) => (format = v)}
          options={[{ value: 'ntfy', label: 'ntfy' }, { value: 'gotify', label: 'Gotify' }, { value: 'apprise', label: 'Apprise' }, { value: 'discord', label: 'Discord' }, { value: 'slack', label: 'Slack' }, { value: 'generic', label: 'JSON' }]} />
      </div>
      {#if format === 'ntfy' || format === 'apprise'}
        <div class="field">
          <label for="alert-topic">{format === 'ntfy' ? t('adminAlertsTopic') : t('adminAlertsTag')}</label>
          <input id="alert-topic" bind:value={topic} placeholder={format === 'ntfy' ? 'periscope' : 'periscope'} autocomplete="off" spellcheck="false" disabled={locked}>
        </div>
      {/if}
      {#if format === 'ntfy' || format === 'gotify'}
        <div class="field">
          <label for="alert-token">{format === 'gotify' ? t('adminAlertsAppToken') : t('adminAlertsAccessToken')}</label>
          {#if tokenSet && !changingToken}
            <div class="held">
              <input id="alert-token" value="••••••••" readonly disabled>
              {#if !locked}<button class="button small" type="button" onclick={() => (changingToken = true)}>{t('adminEmailPassChange')}</button>{/if}
            </div>
          {:else}
            <PasswordInput id="alert-token" bind:value={token} autocomplete="off" disabled={locked} />
          {/if}
        </div>
      {/if}
      <label class="row">
        <input type="checkbox" role="switch" class="toggle" bind:checked={email} disabled={locked || !emailPossible}>
        <span><b>{t('adminAlertsEmail')}</b><span class="hint">{emailPossible ? t('adminAlertsEmailBody') : t('adminAlertsEmailNeeds')}</span></span>
      </label>
      <div class="field narrow">
        <label for="alert-grace">{t('adminAlertsGrace')}</label>
        <input id="alert-grace" type="number" min="1" max="1440" bind:value={grace} disabled={locked}>
      </div>
      {#if error}<p class="error" role="alert">{error}</p>{/if}
      <div class="end">
        <button class="button" type="button" disabled={busy || (!webhookSet && !webhook.trim() && !email)} onclick={test}>{t('adminAlertsTest')}</button>
        {#if !locked}<button class="button primary" disabled={busy}>{t('manageSave')}</button>{/if}
      </div>
    </form>
  {:else if loadError}
    <LoadError error={loadError} onRetry={load} />
  {:else}
    <Spinner />
  {/if}
</section>

<style>
  .bare { display: flex; flex-direction: column; gap: var(--s4); }
  form { display: flex; flex-direction: column; gap: var(--s4); }
  .field { display: flex; flex-direction: column; gap: var(--s2); font-size: var(--fs-meta); font-weight: 600; min-width: 0; }
  .field.narrow { max-width: 260px; }
  .held { display: flex; gap: var(--s2); }
  .held input { flex: 1; min-width: 0; }
  /* The switch on the right, as everywhere (the app's too). */
  .row { display: flex; flex-direction: row-reverse; justify-content: space-between; gap: 14px; align-items: flex-start; cursor: pointer; font-size: var(--fs-body); }
  .row .toggle { margin-top: 2px; flex: none; }
  .hint { display: block; font-size: var(--fs-meta); font-weight: 400; color: var(--text-3); }
  .lock { margin: 0; padding: 10px 14px; border-radius: var(--r-md); background: var(--raised); color: var(--text-2); font-size: var(--fs-body); }
  .end { display: flex; justify-content: flex-end; align-items: center; gap: 10px; flex-wrap: wrap; }
  .button.small { height: 44px; padding: 0 var(--s4); font-size: var(--fs-body); }
</style>
