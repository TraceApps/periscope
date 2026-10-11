<!-- Server > Overview (admins): the version, who and what's on it, then a
     line per check (lib/health.js), what needs you first, each opening
     where it's fixed. The app's Overview is the same. -->
<script>
  import { api } from './api.js';
  import { healthLines } from './health.js';
  import { t } from './i18n.js';
  import Icon from './Icon.svelte';
  import LoadError from './LoadError.svelte';
  import Spinner from './Spinner.svelte';

  let { onTab, onGo } = $props();

  let health = $state(null);
  let error = $state('');

  async function load() {
    error = '';
    try {
      health = await api('GET', '/health');
    } catch (e) {
      error = e.message;
    }
  }
  load();

  const lines = $derived(health ? healthLines(health) : []);
  const needs = $derived(lines.filter((l) => l.state === 'attention').length);

  function open(e, to) {
    e.preventDefault();
    if (to.startsWith('#')) onTab(to.slice(1));
    else onGo(to);
  }
</script>

{#if error}
  <LoadError {error} onRetry={load} />
{:else if !health}
  <Spinner />
{:else}
  <section class="card" aria-labelledby="overview">
    <h2 id="overview" class="sr-only">{t('serverSectionOverview')}</h2>
    <div class="facts">
      <span class="version">{t('settingsVersion', { version: health.version })}</span>
      <span>{t('healthPeople', { count: health.people })}</span>
      <span>{t('healthOnline', { online: health.online, total: health.computers })}</span>
      {#if health.in_use > 0}<span>{t('healthInUse', { count: health.in_use })}</span>{/if}
    </div>
    <p class="verdict" class:needs={needs > 0} role="status">
      <Icon name={needs > 0 ? 'warning' : 'check-circle'} />
      {needs > 0 ? t('healthNeedsYou', { count: needs }) : t('healthAllSet')}
    </p>
    <ul>
      {#each lines as l (l.key)}
        <li class={l.state}>
          <a href={l.to.startsWith("#") ? `/server${l.to}` : l.to} onclick={(e) => open(e, l.to)}>
            <span class="mark" aria-hidden="true">
              {#if l.state === 'attention'}<Icon name="warning" />{:else if l.state === 'ok'}<Icon name="check-circle" />{:else}<span class="dot"></span>{/if}
            </span>
            <span class="what">
              <b>{l.title}</b>
              <span class="detail">{l.detail}</span>
            </span>
            <span class="go" aria-hidden="true"><Icon name="caret-right" size={18} /></span>
          </a>
        </li>
      {/each}
    </ul>
  </section>
{/if}

<style>
  /* Across both of the page's columns: it's the whole tab. */
  .card { display: flex; flex-direction: column; gap: 16px; padding: 24px; border: 1px solid var(--border); border-radius: var(--r-md);
    background: var(--surface); column-span: all; }
  .sr-only { position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%); white-space: nowrap; }
  .facts { display: flex; flex-wrap: wrap; gap: 6px 18px; font-size: 14px; color: var(--text-2); }
  .version { font-family: var(--mono); font-size: 13px; color: var(--text); }
  .verdict { display: flex; align-items: center; gap: 10px; font-size: 17px; font-weight: 600; color: var(--online); }
  .verdict.needs { color: var(--accent); }
  ul { margin: 0; padding: 0; list-style: none; border: 1px solid var(--border); border-radius: var(--r-md); }
  li + li { border-top: 1px solid var(--border); }
  a { display: flex; align-items: center; gap: 14px; padding: 12px 14px; color: var(--text); text-decoration: none; }
  a:hover { background: var(--high); }
  a:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; border-radius: var(--r-sm); }
  .mark { display: inline-flex; align-items: center; justify-content: center; width: 20px; flex: none; }
  .ok .mark { color: var(--online); }
  .attention .mark { color: var(--accent); }
  .dot { width: 8px; height: 8px; border-radius: 50%; background: var(--text-3); }
  .what { display: flex; flex-direction: column; gap: 2px; flex: 1 1 0; min-width: 0; font-size: 14px; }
  .detail { color: var(--text-2); font-size: 13px; overflow-wrap: anywhere; }
  .attention .detail { color: var(--text); }
  .info b { font-weight: 600; color: var(--text-2); }
  .go { display: inline-flex; color: var(--text-3); }
</style>
