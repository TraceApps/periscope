<!-- Settings > Alerts: where a message goes when a watched computer has been
     offline a while, and when it's back. A computer is watched from its own
     page. Optional. -->
<script>
  import { api } from './api.js';
  import Segmented from './Segmented.svelte';
  import PasswordInput from './PasswordInput.svelte';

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
  let saved = $state('');
  let error = $state('');
  let busy = $state(false);
  let testResult = $state('');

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
    } catch (e) {
      error = e.message;
    }
  }
  $effect(() => {
    load();
  });

  async function save(e) {
    e?.preventDefault();
    busy = true;
    error = '';
    saved = '';
    try {
      const body = { format, topic, email, grace_minutes: Number(grace) || 5 };
      if (changingToken) body.token = token;
      if (changing) body.webhook = webhook;
      await api('PUT', '/alerts', body);
      saved = 'Saved.';
      await load();
    } catch (err) {
      error = err.message;
    }
    busy = false;
  }

  async function test() {
    busy = true;
    error = '';
    testResult = '';
    try {
      // What's typed is saved first, so the test is of what's shown.
      if (!locked) await save();
      const r = await api('POST', '/alerts/test');
      const bits = [];
      if (r.results.webhook) bits.push(r.results.webhook === 'ok' ? 'Webhook: sent.' : `Webhook: ${r.results.webhook}`);
      if (r.results.email) bits.push('Email: sent to the admins.');
      testResult = bits.join(' ');
    } catch (err) {
      error = err.message;
    }
    busy = false;
  }
</script>

<section class="card" aria-labelledby="alerts">
  <h2 id="alerts">Alerts</h2>
  <p class="muted">
    Get a message when a computer you watch has been offline for a while, and when it's back: through ntfy, Gotify,
    Apprise, Discord, Slack or any service that takes a webhook, and by email to the admins. Turn on <b>Offline Alerts</b> on a computer's page to watch it.
  </p>
  {#if locked}
    <p class="lock" role="status">These are set by the server's environment (PERISCOPE_ALERT_...), so they're shown here and can't be changed.</p>
  {/if}
  {#if loaded}
    <form onsubmit={save}>
      <div class="field">
        <label for="alert-hook">{format === 'ntfy' ? 'ntfy Server' : format === 'gotify' ? 'Gotify Server' : format === 'apprise' ? 'Apprise Server' : 'Webhook'}</label>
        {#if webhookSet && !changing}
          <div class="held">
            <input id="alert-hook" value={hint} readonly disabled>
            {#if !locked}<button class="button small" type="button" onclick={() => (changing = true)}>Change</button>{/if}
          </div>
        {:else}
          <input id="alert-hook" bind:value={webhook} placeholder={format === 'gotify' ? 'https://gotify.example.com' : format === 'apprise' ? 'https://apprise.example.com' : format === 'ntfy' ? 'https://ntfy.sh' : 'https://example.com/hook'} autocomplete="off" spellcheck="false" disabled={locked}>
        {/if}
      </div>
      <div class="field">
        <span class="label">Format</span>
        <Segmented small label="Format" value={format} disabled={locked} onchange={(v) => (format = v)}
          options={[{ value: 'ntfy', label: 'ntfy' }, { value: 'gotify', label: 'Gotify' }, { value: 'apprise', label: 'Apprise' }, { value: 'discord', label: 'Discord' }, { value: 'slack', label: 'Slack' }, { value: 'generic', label: 'JSON' }]} />
      </div>
      {#if format === 'ntfy' || format === 'apprise'}
        <div class="field">
          <label for="alert-topic">{format === 'ntfy' ? 'Topic' : 'Tag (Optional)'}</label>
          <input id="alert-topic" bind:value={topic} placeholder={format === 'ntfy' ? 'periscope' : 'periscope'} autocomplete="off" spellcheck="false" disabled={locked}>
        </div>
      {/if}
      {#if format === 'ntfy' || format === 'gotify'}
        <div class="field">
          <label for="alert-token">{format === 'gotify' ? 'Application Token' : 'Access Token (Optional)'}</label>
          {#if tokenSet && !changingToken}
            <div class="held">
              <input id="alert-token" value="••••••••" readonly disabled>
              {#if !locked}<button class="button small" type="button" onclick={() => (changingToken = true)}>Change</button>{/if}
            </div>
          {:else}
            <PasswordInput id="alert-token" bind:value={token} autocomplete="off" disabled={locked} />
          {/if}
        </div>
      {/if}
      <label class="row">
        <input type="checkbox" class="toggle" bind:checked={email} disabled={locked || !emailPossible}>
        <span><b>Email the admins</b><span class="hint">{emailPossible ? 'Each admin with an address under Account.' : 'Set up Email above first.'}</span></span>
      </label>
      <div class="field narrow">
        <label for="alert-grace">Wait Before Alerting (Minutes)</label>
        <input id="alert-grace" type="number" min="1" max="1440" bind:value={grace} disabled={locked}>
      </div>
      {#if error}<p class="error" role="alert">{error}</p>{/if}
      {#if testResult}<p class="ok" role="status">{testResult}</p>{/if}
      <div class="end">
        {#if saved}<span class="saved" role="status">{saved}</span>{/if}
        <button class="button" type="button" disabled={busy || (!webhookSet && !webhook.trim() && !email)} onclick={test}>Send Test</button>
        {#if !locked}<button class="button primary" disabled={busy}>Save</button>{/if}
      </div>
    </form>
  {/if}
</section>

<style>
  .card { display: flex; flex-direction: column; gap: 16px; padding: 24px; border: 1px solid var(--border); border-radius: 14px;
    background: var(--surface); }
  form { display: flex; flex-direction: column; gap: 16px; }
  .field { display: flex; flex-direction: column; gap: 8px; font-size: 13px; font-weight: 600; min-width: 0; }
  .field.narrow { max-width: 260px; }
  .field input { height: 46px; padding: 0 14px; border-radius: var(--radius); border: 1px solid var(--border-strong);
    background: var(--surface); color: var(--text); font-size: 15px; font-weight: 400; }
  .field input:disabled { opacity: 0.6; }
  .held { display: flex; gap: 8px; }
  .held input { flex: 1; min-width: 0; }
  .row { display: flex; gap: 14px; align-items: flex-start; cursor: pointer; font-size: 14px; }
  .row .toggle { margin-top: 2px; }
  .hint { display: block; font-size: 13px; font-weight: 400; color: var(--text-3); }
  .lock { margin: 0; padding: 10px 14px; border-radius: var(--radius); background: var(--raised); color: var(--text-2); font-size: 14px; }
  .end { display: flex; justify-content: flex-end; align-items: center; gap: 10px; flex-wrap: wrap; }
  .saved, .ok { margin: 0; color: var(--online); font-size: 14px; }
  .button.small { height: 46px; padding: 0 16px; font-size: 14px; }
</style>
